# frozen_string_literal: true

require "yaml"

module WebDataCollector
  module Exporters
    class YamlExporter
      EXTENSIONS = [".yml", ".yaml"].freeze

      def render(rows)
        rows.map { |row| row.transform_keys(&:to_s) }.to_yaml
      end
    end
  end
end
