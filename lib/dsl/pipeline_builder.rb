# frozen_string_literal: true

module WebDataCollector
  module DSL
    class FieldsBuilder
      def initialize(target)
        @target = target
      end

      def field(name, **options)
        @target << FieldRule.new(name: name, **options)
      end
    end

    class ExtractBuilder < FieldsBuilder
      def initialize(pipeline)
        super(pipeline.fields)
        @pipeline = pipeline
      end

      def item(selector)
        @pipeline.item_selector = selector
      end

      def details(from:, &block)
        raise DslError, "details: потрібен блок з полями" unless block

        @pipeline.detail_url_field = from.to_sym
        FieldsBuilder.new(@pipeline.detail_fields).instance_eval(&block)
      end
    end

    class PipelineBuilder
      DEFAULT_DATABASE = "data/items.sqlite3"

      def self.build(name, default_database: DEFAULT_DATABASE, &block)
        raise DslError, "pipeline '#{name}': потрібен блок з описом" unless block

        pipeline = Pipeline.new(name)
        new(pipeline, default_database).instance_eval(&block)
        pipeline
      end

      def initialize(pipeline, default_database)
        @pipeline = pipeline
        @default_database = default_database
      end

      def source(url, next_page: nil, max_pages: 1)
        @pipeline.source_url = url
        @pipeline.next_page = next_page
        @pipeline.max_pages = max_pages
      end

      def extract(&block)
        raise DslError, "extract: потрібен блок з полями" unless block

        ExtractBuilder.new(@pipeline).instance_eval(&block)
      end

      def filter(field = nil, &condition)
        @pipeline.filters << ItemFilter.new(field: field, &condition)
      end

      def sort_by(field, order: :asc)
        @pipeline.sort = { field: field.to_sym, order: order.to_sym }
      end

      def unique_by(field)
        @pipeline.unique_key = field.to_sym
      end

      def save_to(adapter, table:, path: @default_database)
        @pipeline.storage = { adapter: adapter.to_sym, table: table.to_s, path: path }
      end

      def export(format, path:)
        @pipeline.exports << { format: format.to_sym, path: path }
      end

      def download_images(field, to:)
        @pipeline.images = { field: field.to_sym, directory: to }
      end

      def archive(path)
        @pipeline.archive_path = path
      end

      def send_archive(to:)
        @pipeline.mail_to = to
      end
    end
  end
end
