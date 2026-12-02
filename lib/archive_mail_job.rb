# frozen_string_literal: true

require "pony"
require "sidekiq"

module WebDataCollector
  # Фонове надсилання архіву. Помилка SMTP призводить до повтору засобами Sidekiq.
  class ArchiveMailJob
    include Sidekiq::Job

    sidekiq_options queue: "default", retry: 3
    sidekiq_retries_exhausted { |job, _error| DeliveryLog.new(logger: Sidekiq.logger).exhausted(job["jid"]) }

    def perform(path, recipient, subject)
      details = { recipient: recipient, subject: subject, archive: path }
      begin
        deliver(path, recipient, subject)
      rescue StandardError => e
        record(error: "#{e.class}: #{e.message}", **details)
        raise
      end
      record(**details)
      logger.info("Архів #{path} надіслано")
    end

    private

    def record(**details)
      DeliveryLog.new(logger: logger).attempt(jid, **details) if jid
    end

    def deliver(path, recipient, subject)
      raise ExportError, "Архів не знайдено: #{path}" unless File.file?(path)

      Pony.mail(
        to: recipient,
        from: ENV.fetch("MAIL_FROM", "collector@example.com"),
        subject: subject,
        charset: "UTF-8",
        body: "Результати збору даних у вкладенні: #{File.basename(path)}",
        attachments: { File.basename(path) => File.binread(path) },
        via: :smtp,
        via_options: smtp_options
      )
    end

    def smtp_options
      options = { address: ENV.fetch("SMTP_HOST", "localhost"), port: ENV.fetch("SMTP_PORT", "1025").to_i }
      return options if ENV["SMTP_USER"].to_s.empty?

      options.merge(user_name: ENV["SMTP_USER"], password: ENV["SMTP_PASSWORD"], authentication: :plain)
    end
  end
end
