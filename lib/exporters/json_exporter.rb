# frozen_string_literal: true

require "json"

module WebDataCollector
  module Exporters
    class JsonExporter
      EXTENSIONS = [".json"].freeze

      def render(rows)
        "#{JSON.pretty_generate(rows)}\n"
      end
    end
  end
end
