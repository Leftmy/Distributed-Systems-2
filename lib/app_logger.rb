# frozen_string_literal: true

require "fileutils"
require "logger"

module WebDataCollector
  module AppLogger
    LEVELS = %w[debug info warn error fatal].freeze

    def self.build(path:, level: "info")
      FileUtils.mkdir_p(File.dirname(path))
      ::Logger.new(path, 5, 1_048_576, level: level).tap do |logger|
        logger.formatter = proc do |severity, time, _, message|
          "#{time.strftime('%Y-%m-%d %H:%M:%S')} #{severity.ljust(5)} #{message}\n"
        end
      end
    rescue SystemCallError => e
      raise ConfigurationError, "Не вдалося відкрити журнал #{path}: #{e.message}"
    end
  end
end
