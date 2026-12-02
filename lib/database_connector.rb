# frozen_string_literal: true

require "fileutils"
require "sqlite3"

module WebDataCollector
  class DatabaseConnector
    COLUMN_TYPES = { integer: "INTEGER", light_years: "INTEGER", float: "REAL" }.freeze
    IDENTIFIER = /\A[A-Za-z_][A-Za-z0-9_]*\z/

    def initialize(path:, table:, unique_key:, fields:)
      @table = identifier(table)
      @key = identifier(unique_key)
      @columns = fields.to_h { |field| [identifier(field.name), COLUMN_TYPES.fetch(field.type, "TEXT")] }
      @columns["collected_at"] = "TEXT"
      guard do
        FileUtils.mkdir_p(File.dirname(path))
        @db = SQLite3::Database.new(path, results_as_hash: true)
        @db.busy_timeout = 5_000
        prepare_table
      end
    end

    def save(collection)
      counts = { inserted: 0, updated: 0, unchanged: 0 }
      guard { @db.transaction { collection.each { |item| counts[upsert(item)] += 1 } } }
      SaveResult.new(**counts)
    end

    def all
      guard do
        rows = @db.execute(%(SELECT #{quoted(@columns.keys)} FROM "#{@table}" ORDER BY id))
        ItemCollection.new(rows.map { |row| Item.from_hash(row) })
      end
    end

    def find(key)
      guard do
        row = @db.get_first_row(%(SELECT #{quoted(@columns.keys)} FROM "#{@table}" WHERE "#{@key}" = ?), [key])
        row && Item.from_hash(row)
      end
    end

    def count
      guard { @db.execute(%(SELECT COUNT(*) AS total FROM "#{@table}")).first["total"] }
    end

    def close
      @db.close if @db && !@db.closed?
    end

    private

    def prepare_table
      definitions = @columns.map { |name, type| %("#{name}" #{type}) }.join(", ")
      @db.execute(%(CREATE TABLE IF NOT EXISTS "#{@table}" (id INTEGER PRIMARY KEY AUTOINCREMENT, #{definitions})))
      existing = @db.table_info(@table).map { |column| column["name"] }
      (@columns.keys - existing).each do |name|
        @db.execute(%(ALTER TABLE "#{@table}" ADD COLUMN "#{name}" #{@columns[name]}))
      end
      @db.execute(%(CREATE UNIQUE INDEX IF NOT EXISTS "idx_#{@table}_#{@key}" ON "#{@table}" ("#{@key}")))
    end

    def upsert(item)
      values = item.serialize.transform_keys(&:to_s).slice(*@columns.keys).compact
      key = values.fetch(@key) { raise StorageError, "Запис не має ключового поля '#{@key}': #{item}" }
      current = @db.get_first_row(%(SELECT * FROM "#{@table}" WHERE "#{@key}" = ?), [key])
      return insert(values) unless current
      return :unchanged if values.except("collected_at").all? { |name, value| current[name] == value }

      assignments = values.keys.map { |name| %("#{name}" = ?) }.join(", ")
      @db.execute(%(UPDATE "#{@table}" SET #{assignments} WHERE "#{@key}" = ?), values.values + [key])
      :updated
    end

    def insert(values)
      marks = Array.new(values.size, "?").join(", ")
      @db.execute(%(INSERT INTO "#{@table}" (#{quoted(values.keys)}) VALUES (#{marks})), values.values)
      :inserted
    end

    def quoted(names)
      names.map { |name| %("#{name}") }.join(", ")
    end

    # Імена таблиць і стовпців не можна передати параметром SQL, тому їх суворо перевіряємо.
    def identifier(name)
      return name.to_s if name.to_s.match?(IDENTIFIER)

      raise StorageError, "Некоректне ім'я таблиці або стовпця: #{name.inspect}"
    end

    def guard
      yield
    rescue SQLite3::Exception, SystemCallError => e
      raise StorageError, "Помилка SQLite: #{e.message}"
    end
  end
end
