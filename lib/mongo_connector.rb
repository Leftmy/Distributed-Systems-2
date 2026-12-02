# frozen_string_literal: true

require "mongo"

module WebDataCollector
  class MongoConnector
    def initialize(url:, table:, unique_key:, fields:)
      @key = unique_key.to_s
      @columns = fields.map { |field| field.name.to_s } + ["collected_at"]
      guard do
        @client = Mongo::Client.new(url, server_selection_timeout: 5, logger: ::Logger.new(File::NULL))
        @documents = @client[table]
        @documents.indexes.create_one({ @key => 1 }, unique: true)
      end
    rescue StorageError
      close
      raise
    end

    def save(collection)
      counts = { inserted: 0, updated: 0, unchanged: 0 }
      guard { collection.each { |item| counts[upsert(item)] += 1 } }
      SaveResult.new(**counts)
    end

    def all
      guard { ItemCollection.new(@documents.find.sort(_id: 1).map { |document| to_item(document) }) }
    end

    def find(key)
      guard do
        document = @documents.find(@key => key).first
        document && to_item(document)
      end
    end

    def count
      guard { @documents.count_documents }
    end

    def close
      @client&.close
    end

    private

    def upsert(item)
      values = item.serialize.transform_keys(&:to_s).slice(*@columns).compact
      key = values.fetch(@key) { raise StorageError, "Запис не має ключового поля '#{@key}': #{item}" }
      current = @documents.find(@key => key).first
      return :unchanged if current && values.except("collected_at").all? { |name, value| current[name] == value }

      @documents.update_one({ @key => key }, { "$set" => values }, upsert: true)
      current ? :updated : :inserted
    end

    def to_item(document)
      Item.from_hash(@columns.to_h { |name| [name, document[name]] })
    end

    def guard
      yield
    rescue Mongo::Error => e
      raise StorageError, "Помилка MongoDB: #{e.message}"
    end
  end
end
