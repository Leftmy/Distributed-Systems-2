# frozen_string_literal: true

module WebDataCollector
  SaveResult = Struct.new(:inserted, :updated, :unchanged, keyword_init: true) do
    def saved
      inserted + updated
    end
  end

  module Storage
    ADAPTERS = %i[sqlite mongodb].freeze

    def self.open(pipeline, mongo_url: nil)
      options = { table: pipeline.storage[:table], unique_key: pipeline.unique_key, fields: pipeline.all_fields }
      case pipeline.storage[:adapter]
      when :sqlite then DatabaseConnector.new(path: pipeline.storage[:path], **options)
      when :mongodb
        raise ConfigurationError, "Для MongoDB задайте змінну середовища MONGO_URL" if mongo_url.to_s.empty?

        MongoConnector.new(url: mongo_url, **options)
      else raise ConfigurationError, "Непідтримуване сховище: #{pipeline.storage[:adapter]}"
      end
    end
  end
end
