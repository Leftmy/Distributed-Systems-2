# frozen_string_literal: true

module WebDataCollector
  class PipelineRunner
    def initialize(config, engine: Engine.new(config))
      @config = config
      @engine = engine
    end

    def run_file(path)
      pipelines = DSL::Loader.new(default_database: @config.fetch("database.path")).load_file(path)
      pipelines.each { |pipeline| PipelineValidator.new(pipeline).validate! }
      pipelines.map { |pipeline| @engine.execute(pipeline) }
    rescue ConfigurationError => e
      @engine.logger.error("DSL: #{e.message}")
      raise
    end
  end
end
