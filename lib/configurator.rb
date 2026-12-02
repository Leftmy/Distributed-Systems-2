# frozen_string_literal: true

require "date"
require "yaml"

module WebDataCollector
  class Configurator
    DEFAULTS = {
      "application" => { "name" => "web_data_collector", "log_level" => "info", "log_file" => "logs/application.log" },
      "http" => {
        "user_agent" => "web_data_collector/1.0 (educational project)",
        "timeout" => 15, "delay" => 0.5, "retries" => 2, "threads" => 3, "respect_robots" => true
      }
    }.freeze
    REQUIRED = %w[source.url source.item fields database.adapter database.path database.table
                  database.unique_key output.directory output.format].freeze

    def self.load(path, env: ENV)
      new(YAML.safe_load_file(path, permitted_classes: [Date]), env: env)
    rescue Errno::ENOENT
      raise ConfigurationError, "Файл конфігурації не знайдено: #{path}"
    rescue SystemCallError, Psych::Exception => e
      raise ConfigurationError, "Не вдалося прочитати #{path}: #{e.message}"
    end

    def initialize(settings, env: ENV)
      raise ConfigurationError, "Конфігурація повинна бути набором параметрів YAML" unless settings.is_a?(Hash)

      @env = env
      @settings = settings.merge(DEFAULTS) { |_, given, default| given.is_a?(Hash) ? default.merge(given) : default }
      validate!
    end

    # fetch("database.path")
    def fetch(path)
      path.split(".").reduce(@settings) { |node, key| node.is_a?(Hash) ? node[key] : nil }
    end

    def mongo_url
      @env["MONGO_URL"]
    end

    def database_adapter
      override = @env["DATABASE_ADAPTER"].to_s
      (override.empty? ? fetch("database.adapter") : override).to_sym
    end

    def http_options
      %w[user_agent timeout delay retries respect_robots].to_h { |name| [name.to_sym, fetch("http.#{name}")] }
    end

    def pipeline
      Pipeline.new(fetch("application.name")).tap do |pipeline|
        describe_source(pipeline)
        pipeline.filters.concat(Array(fetch("filters")).map { |filter| ItemFilter.from_config(filter) })
        if fetch("sort")
          pipeline.sort = { field: fetch("sort.field").to_s.to_sym, order: (fetch("sort.order") || "asc").to_sym }
        end
        pipeline.unique_key = fetch("database.unique_key").to_sym
        pipeline.storage = { adapter: database_adapter, table: fetch("database.table"), path: fetch("database.path") }
        pipeline.exports.concat(build_exports)
      end
    end

    private

    def describe_source(pipeline)
      pipeline.source_url = fetch("source.url")
      pipeline.item_selector = fetch("source.item")
      pipeline.next_page = fetch("source.next_page")
      pipeline.max_pages = fetch("source.max_pages") || 1
      pipeline.fields.concat(build_fields("fields"))
      pipeline.detail_url_field = fetch("details.from")&.to_sym
      pipeline.detail_fields.concat(build_fields("details.fields"))
    end

    def validate!
      problems = REQUIRED.select { |path| blank?(fetch(path)) }.map { |path| "не вказано #{path}" }
      unless AppLogger::LEVELS.include?(fetch("application.log_level"))
        problems << "application.log_level має бути одним із: #{AppLogger::LEVELS.join(', ')}"
      end
      problems << "http.timeout має бути додатним числом" unless number?("http.timeout") && fetch("http.timeout").positive?
      problems << "http.delay має бути невід'ємним числом" unless number?("http.delay") && !fetch("http.delay").negative?
      problems << "http.retries має бути цілим числом від 0 до 10" unless integer_in?("http.retries", 0..10)
      problems << "http.threads має бути цілим числом від 1 до 16" unless integer_in?("http.threads", 1..16)
      problems << "fields має бути набором полів" unless blank?(fetch("fields")) || fetch("fields").is_a?(Hash)
      return if problems.empty?

      raise ConfigurationError, "Некоректна конфігурація:\n  - #{problems.join("\n  - ")}"
    end

    def build_fields(path)
      (fetch(path) || {}).map do |name, options|
        raise ConfigurationError, "Поле '#{name}' повинно мати параметри" unless options.is_a?(Hash)

        FieldRule.new(name: name, **options.transform_keys(&:to_sym))
      rescue ArgumentError => e
        raise ConfigurationError, "Поле '#{name}': #{e.message}"
      end
    end

    def build_exports
      Array(fetch("output.format")).map do |format|
        extension = format == "yaml" ? "yml" : format
        path = File.join(fetch("output.directory"), "#{fetch('database.table')}.#{extension}")
        { format: format.to_s.to_sym, path: path }
      end
    end

    def blank?(value)
      value.nil? || (value.respond_to?(:empty?) && value.empty?)
    end

    def number?(path)
      fetch(path).is_a?(Numeric)
    end

    def integer_in?(path, range)
      fetch(path).is_a?(Integer) && range.cover?(fetch(path))
    end
  end
end
