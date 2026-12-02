# frozen_string_literal: true

module WebDataCollector
  class Error < StandardError; end

  class ConfigurationError < Error; end
  class DslError < ConfigurationError; end
  class NetworkError < Error; end
  class ParsingError < Error; end
  class ProcessingError < Error; end
  class StorageError < Error; end
  class ExportError < Error; end
end
