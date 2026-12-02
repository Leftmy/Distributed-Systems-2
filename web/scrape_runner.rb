# frozen_string_literal: true

module WebDataCollector
  class ScrapeRunner
    SOURCES = {
      "yaml" => -> { Engine.new(Configurator.load("config/settings.yml")).run.to_s },
      "dsl" => lambda do
        PipelineRunner.new(Configurator.load("config/settings.yml")).run_file("dsl/webb_pipeline.rb").join("\n\n")
      end
    }.freeze

    attr_reader :message

    def initialize(sources = SOURCES)
      @sources = sources
      @mutex = Mutex.new
      @running = false
    end

    def running?
      @mutex.synchronize { @running }
    end

    def start(name)
      job = @sources.fetch(name)
      @mutex.synchronize do
        return if @running

        @running = true
        @message = nil
      end
      Thread.new { finish(run(job)) }
    end

    def when_idle
      @mutex.synchronize do
        return false if @running

        yield
        @message = nil
        true
      end
    end

    private

    def run(job)
      job.call
    rescue Error => e
      "Помилка: #{e.message}"
    rescue StandardError, ScriptError => e
      "Неочікувана помилка: #{e.class}: #{e.message}"
    end

    def finish(message)
      @mutex.synchronize do
        @message = message
        @running = false
      end
    end
  end
end
