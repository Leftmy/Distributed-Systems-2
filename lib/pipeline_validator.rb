# frozen_string_literal: true

require "uri"

module WebDataCollector
  class PipelineValidator
    def initialize(pipeline, root: Dir.pwd)
      @pipeline = pipeline
      @root = File.expand_path(root)
      @errors = []
    end

    def validate!
      @errors = []
      check_source
      check_fields
      check_processing
      check_storage
      check_outputs
      return pipeline if @errors.empty?

      raise ConfigurationError, "Некоректний опис '#{pipeline.name}':\n  - #{@errors.join("\n  - ")}"
    end

    private

    attr_reader :pipeline

    def add(message)
      @errors << message
    end

    def check_source
      add("не вказано назву") if pipeline.name.to_s.strip.empty?
      if pipeline.source_url.to_s.strip.empty?
        add("не вказано адресу джерела (source)")
      elsif !http_url?(pipeline.source_url)
        add("некоректна адреса джерела: #{pipeline.source_url.inspect}")
      end
      unless pipeline.max_pages.is_a?(Integer) && (1..100).cover?(pipeline.max_pages)
        add("max_pages має бути цілим числом від 1 до 100")
      end
      return if pipeline.next_page.nil? || FieldRule.valid_selector?(pipeline.next_page)

      add("некоректний селектор наступної сторінки: #{pipeline.next_page.inspect}")
    end

    def check_fields
      unless FieldRule.valid_selector?(pipeline.item_selector)
        add("некоректний селектор картки запису (item): #{pipeline.item_selector.inspect}")
      end
      add("не визначено жодного поля") if pipeline.fields.empty?
      pipeline.all_fields.each { |field| field.errors.each { |message| add(message) } }
      pipeline.all_fields.map(&:name).tally.each do |name, count|
        add("поле '#{name}' визначено кілька разів (#{count})") if count > 1
      end
      return if pipeline.detail_fields.empty? || pipeline.fields.map(&:name).include?(pipeline.detail_url_field)

      add("details: поле з адресою '#{pipeline.detail_url_field}' не визначено")
    end

    def check_processing
      pipeline.filters.each { |filter| known_field(filter.field, "filter") if filter.field }
      if pipeline.sort
        known_field(pipeline.sort[:field], "sort_by")
        add("sort_by: порядок має бути asc або desc") unless %i[asc desc].include?(pipeline.sort[:order])
      end
      return add("не вказано унікальний ключ (unique_by)") unless pipeline.unique_key

      key = pipeline.all_fields.find { |field| field.name == pipeline.unique_key }
      return add("унікальний ключ '#{pipeline.unique_key}' не визначено серед полів") unless key

      add("поле унікального ключа '#{key.name}' має бути required") unless key.required
    end

    def check_storage
      storage = pipeline.storage
      return add("не вказано сховище (save_to)") unless storage

      unless Storage::ADAPTERS.include?(storage[:adapter])
        add("непідтримуване сховище '#{storage[:adapter]}' (доступні: #{Storage::ADAPTERS.join(', ')})")
      end
      unless storage[:table].to_s.match?(DatabaseConnector::IDENTIFIER)
        add("некоректна назва таблиці: #{storage[:table].inspect}")
      end
      check_path(storage[:path], "шлях до бази даних") if storage[:adapter] == :sqlite
    end

    def check_outputs
      pipeline.exports.each { |export| check_export(export) }
      if pipeline.images
        known_field(pipeline.images[:field], "download_images")
        check_path(pipeline.images[:directory], "каталог зображень")
      end
      check_path(pipeline.archive_path, "шлях архіву", [".zip"]) if pipeline.archive_path
      check_mail if pipeline.mail_to
    end

    def check_export(export)
      exporter = Exporters::FORMATS[export[:format]]
      return check_path(export[:path], "шлях експорту", exporter::EXTENSIONS) if exporter

      add("непідтримуваний формат експорту '#{export[:format]}' (доступні: #{Exporters::FORMATS.keys.join(', ')})")
    end

    def check_mail
      add("надсилання поштою потребує архіву (archive)") unless pipeline.archive_path
      return if pipeline.mail_to.to_s.match?(URI::MailTo::EMAIL_REGEXP)

      add("некоректна адреса отримувача: #{pipeline.mail_to.inspect}")
    end

    def check_path(path, label, extensions = nil)
      return add("#{label}: не вказано") if path.to_s.strip.empty?

      full = File.expand_path(path.to_s, @root)
      add("#{label}: '#{path}' виходить за межі проєкту") unless full.start_with?("#{@root}/")
      return if extensions.nil? || extensions.include?(File.extname(full).downcase)

      add("#{label}: '#{path}' повинен мати розширення #{extensions.join(' або ')}")
    rescue ArgumentError
      add("#{label}: некоректний шлях #{path.inspect}")
    end

    def known_field(name, label)
      add("#{label}: невідоме поле '#{name}'") unless pipeline.all_fields.map(&:name).include?(name)
    end

    def http_url?(value)
      uri = URI.parse(value.to_s)
      uri.is_a?(URI::HTTP) && !uri.host.to_s.empty?
    rescue URI::InvalidURIError
      false
    end
  end
end
