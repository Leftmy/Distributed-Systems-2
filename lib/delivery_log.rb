# frozen_string_literal: true

require "fileutils"
require "sqlite3"
require "time"

module WebDataCollector
  # Журнал доставки листів: пише конвеєр і Sidekiq, читає вебінтерфейс.
  # Збій журналу не повинен впливати на надсилання, інакше Sidekiq повторив би вже доставлений лист.
  class DeliveryLog
    PATH = "data/deliveries.sqlite3"
    COLUMNS = "job_id, recipient, subject, archive, status, attempts, error, created_at, updated_at"

    def initialize(path: PATH, logger: nil)
      @path = path
      @logger = logger
    end

    # Worker може випередити цей запис, тому наявний рядок не змінюється.
    def queued(job_id, **details)
      write { |db| create(db, job_id, details, "queued") }
    end

    def not_queued(job_id, error:, **details)
      write do |db|
        create(db, job_id, details, "not_queued")
        db.execute("UPDATE deliveries SET error = ? WHERE job_id = ?", [error, job_id])
      end
    end

    # Результат однієї спроби: error = nil означає, що SMTP-сервер прийняв лист.
    def attempt(job_id, error: nil, **details)
      write do |db|
        create(db, job_id, details, "queued")
        db.execute("UPDATE deliveries SET status = ?, attempts = attempts + 1, error = ?, updated_at = ? WHERE job_id = ?",
                   [error ? "retrying" : "sent", error, now, job_id])
      end
    end

    # Sidekiq вичерпав усі повтори.
    def exhausted(job_id)
      write { |db| db.execute("UPDATE deliveries SET status = 'failed', updated_at = ? WHERE job_id = ?", [now, job_id]) }
    end

    def all
      return [] unless File.file?(@path)

      open_db { |db| db.execute("SELECT #{COLUMNS} FROM deliveries ORDER BY created_at DESC, rowid DESC") }
    rescue SQLite3::Exception => e
      raise StorageError, "Не вдалося прочитати журнал доставки: #{e.message}"
    end

    private

    def create(db, job_id, details, status)
      db.execute("INSERT OR IGNORE INTO deliveries (#{COLUMNS}) VALUES (?, ?, ?, ?, ?, 0, NULL, ?, ?)",
                 [job_id, details[:recipient], details[:subject], details[:archive], status, now, now])
    end

    def write
      FileUtils.mkdir_p(File.dirname(@path))
      open_db { |db| db.transaction(:immediate) { yield db } }
    rescue SQLite3::Exception, SystemCallError => e
      @logger&.error("Журнал доставки: #{e.class}: #{e.message}")
    end

    def open_db
      db = SQLite3::Database.new(@path, results_as_hash: true)
      db.busy_timeout = 5_000
      db.execute(<<~SQL)
        CREATE TABLE IF NOT EXISTS deliveries (
          job_id TEXT PRIMARY KEY, recipient TEXT, subject TEXT, archive TEXT, status TEXT NOT NULL,
          attempts INTEGER NOT NULL, error TEXT, created_at TEXT NOT NULL, updated_at TEXT NOT NULL
        )
      SQL
      yield db
    ensure
      db&.close
    end

    def now
      Time.now.utc.iso8601
    end
  end
end
