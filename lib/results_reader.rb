# frozen_string_literal: true

require "sqlite3"

module WebDataCollector
  class ResultsReader
    def self.select(rows, search: "", constellation: "", category: "", sort: nil, descending: false)
      found = rows.select do |row|
        (search.empty? || row.values.any? { |value| value.to_s.downcase.include?(search.downcase) }) &&
          (constellation.empty? || row["constellation"] == constellation) &&
          (category.empty? || categories(row).include?(category))
      end
      return found unless sort

      filled, blank = found.partition { |row| row[sort] }
      filled = filled.sort_by { |row| row[sort].is_a?(Numeric) ? [0, row[sort]] : [1, row[sort].to_s] }
      (descending ? filled.reverse : filled) + blank
    end

    def self.categories(row)
      row["categories"].to_s.split(",").map(&:strip).reject(&:empty?)
    end

    def initialize(path)
      @path = path
    end

    def tables
      query("SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name")
        .map { |row| row["name"] }
    end

    def rows(table)
      raise StorageError, "Таблицю не знайдено: #{table}" unless tables.include?(table)

      query(%(SELECT * FROM "#{table}" ORDER BY id)).map { |row| row.except("id") }
    end

    def drop(table)
      raise StorageError, "Таблицю не знайдено: #{table}" unless tables.include?(table)

      db = SQLite3::Database.new(@path)
      db.busy_timeout = 5_000
      db.execute(%(DROP TABLE "#{table}"))
    rescue SQLite3::Exception => e
      raise StorageError, "Не вдалося видалити таблицю: #{e.message}"
    ensure
      db&.close
    end

    private

    def query(sql)
      return [] unless File.file?(@path)

      db = SQLite3::Database.new(@path, readonly: true, results_as_hash: true)
      db.busy_timeout = 5_000
      db.execute(sql)
    rescue SQLite3::Exception => e
      raise StorageError, "Не вдалося прочитати базу: #{e.message}"
    ensure
      db&.close
    end
  end
end
