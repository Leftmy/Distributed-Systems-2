# frozen_string_literal: true

require "csv"

module WebDataCollector
  module Exporters
    class CsvExporter
      EXTENSIONS = [".csv"].freeze

      def render(rows)
        headers = rows.flat_map(&:keys).uniq
        return "" if headers.empty?

        CSV.generate do |csv|
          csv << headers
          rows.each { |row| csv << row.values_at(*headers) }
        end
      end
    end
  end
end
