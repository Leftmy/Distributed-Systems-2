# frozen_string_literal: true

require "fileutils"
require_relative "exporters/json_exporter"
require_relative "exporters/csv_exporter"
require_relative "exporters/yaml_exporter"

module WebDataCollector
  module Exporters
    FORMATS = { json: JsonExporter, csv: CsvExporter, yaml: YamlExporter }.freeze

    def self.export(collection, format:, path:)
      exporter = FORMATS.fetch(format) { raise ExportError, "Непідтримуваний формат експорту: #{format}" }
      FileUtils.mkdir_p(File.dirname(path))
      File.write(path, exporter.new.render(collection.to_export), encoding: "UTF-8")
      path
    rescue SystemCallError => e
      raise ExportError, "Не вдалося записати #{path}: #{e.message}"
    end
  end
end
