# frozen_string_literal: true

module WebDataCollector
  module DSL
    class Loader
      def initialize(default_database: PipelineBuilder::DEFAULT_DATABASE)
        @default_database = default_database
      end

      def load_file(path)
        raise DslError, "DSL-файл не знайдено: #{path}" unless File.file?(path)
        raise DslError, "DSL-файл повинен мати розширення .rb: #{path}" unless File.extname(path) == ".rb"

        pipelines = []
        load(File.expand_path(path), context(pipelines))
        raise DslError, "#{path} не містить жодного pipeline" if pipelines.empty?

        pipelines
      rescue SyntaxError, NameError, ArgumentError, TypeError => e
        raise DslError, "Помилка в DSL-файлі #{path}: #{e.message}"
      end

      private

      def context(pipelines)
        database = @default_database
        Module.new do
          define_method(:pipeline) do |name, &block|
            pipelines << PipelineBuilder.build(name, default_database: database, &block)
          end
        end
      end
    end
  end
end
