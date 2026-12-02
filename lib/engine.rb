# frozen_string_literal: true

require "concurrent"
require "securerandom"

module WebDataCollector
  # Координує компоненти: парсер -> обробка -> сховище -> експорт -> підсумок.
  class Engine
    attr_reader :logger

    def initialize(config, logger: nil)
      @config = config
      @logger = logger || AppLogger.build(path: config.fetch("application.log_file"),
                                          level: config.fetch("application.log_level"))
    end

    def run
      execute(configured_pipeline)
    end

    def execute(pipeline)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      logger.info("Початок виконання '#{pipeline.name}', джерело: #{pipeline.source_url}")
      report = RunReport.new(name: pipeline.name, source: pipeline.source_url, exports: [])

      items = collect(pipeline, report)
      images = start_image_download(items, pipeline)
      begin
        logged("збереження") { store(items, pipeline, report) }
        logged("експорт") { export(items, pipeline, report) }
      ensure
        images&.wait
      end
      image_paths = finish_image_download(images, report)
      logged("архівування") { archive(image_paths, pipeline, report) } if pipeline.archive_path
      enqueue_mail(pipeline, report) if pipeline.mail_to

      report.duration = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started
      logger.info("Завершено '#{pipeline.name}' за #{report.duration.round(1)} с")
      report
    end

    def stored_items
      pipeline = configured_pipeline
      logged("читання") { with_storage(pipeline, &:all) }
    end

    private

    def configured_pipeline
      logged("конфігурація") { PipelineValidator.new(@config.pipeline).validate! }
    end

    def http
      @http ||= HttpClient.new(**@config.http_options, logger: logger)
    end

    def collect(pipeline, report)
      parser = SimpleWebsiteParser.new(http: http, logger: logger, threads: @config.fetch("http.threads"))
      items = logged("парсинг") { parser.parse(pipeline) }
      report.collected = items.size
      logger.info("Отримано записів: #{items.size}")

      items = logged("обробка") { process(items, pipeline) }
      report.accepted = items.size
      logger.info("Після обробки залишилося записів: #{items.size}")
      logger.warn("Жоден запис не пройшов фільтри") if items.empty?
      items
    end

    def process(items, pipeline)
      items = items.uniq_by(pipeline.unique_key)
      items = items.select { |item| pipeline.filters.all? { |filter| filter.match?(item) } }
      pipeline.sort ? items.sort_by_field(pipeline.sort[:field], order: pipeline.sort[:order]) : items
    end

    def store(items, pipeline, report)
      with_storage(pipeline) do |storage|
        result = storage.save(items)
        report.inserted = result.inserted
        report.updated = result.updated
        report.unchanged = result.unchanged
        report.total_stored = storage.count
        logger.info("Збережено записів: #{result.saved} (нових #{result.inserted}, " \
                    "оновлено #{result.updated}, без змін #{result.unchanged})")
      end
    end

    def with_storage(pipeline)
      storage = Storage.open(pipeline, mongo_url: @config.mongo_url)
      yield storage
    ensure
      storage&.close
    end

    def export(items, pipeline, report)
      pipeline.exports.each do |target|
        report.exports << Exporters.export(items, **target)
        logger.info("Експортовано #{target[:format]}: #{target[:path]}")
      end
    end

    def start_image_download(items, pipeline)
      return unless pipeline.images

      downloader = ImageDownloader.new(http: http, logger: logger, threads: @config.fetch("http.threads"))
      Concurrent::Promises.future { downloader.download(items, **pipeline.images) }
    end

    def finish_image_download(future, report)
      return [] unless future

      _, result, error = future.result
      if error
        logger.error("Завантаження зображень не вдалося: #{error.class}: #{error.message}")
        report.images = 0
        report.images_failed = "завантаження перервано, подробиці в журналі"
        return []
      end
      logger.info("Зображень: #{result.paths.size}, помилок: #{result.failed}")
      report.images = result.paths.size
      report.images_failed = result.failed
      result.paths
    end

    def archive(image_paths, pipeline, report)
      files = report.exports.to_h { |path| [File.basename(path), path] }
      image_paths.each { |path| files["images/#{File.basename(path)}"] = path }
      report.archive = Archiver.create(pipeline.archive_path, files)
      logger.info("Створено архів #{report.archive}, файлів: #{files.size}")
    end

    def enqueue_mail(pipeline, report)
      require_relative "archive_mail_job"
      subject = "Результати: #{pipeline.name}"
      details = { recipient: pipeline.mail_to, subject: subject, archive: pipeline.archive_path }
      deliveries = DeliveryLog.new(logger: logger)
      id = ArchiveMailJob.perform_async(pipeline.archive_path, pipeline.mail_to, subject)
      deliveries.queued(id, **details)
      report.mail = "завдання #{id} передано Sidekiq"
      logger.info("Надсилання архіву поставлено в чергу: #{id}")
    rescue StandardError => e
      report.mail = "не надіслано, черга Sidekiq недоступна"
      logger.error("Sidekiq/Redis: #{e.class}: #{e.message}")
      deliveries&.not_queued("local-#{SecureRandom.hex(8)}", error: "#{e.class}: #{e.message}", **details)
    end

    def logged(stage)
      yield
    rescue StandardError => e
      logger.error("Етап '#{stage}' завершився помилкою: #{e.class}: #{e.message}\n  " \
                   "#{e.backtrace.to_a.first(8).join("\n  ")}")
      raise if e.is_a?(Error)

      raise ProcessingError, "Неочікувана помилка на етапі '#{stage}'. Подробиці - у журналі."
    end
  end
end
