# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/archive_mail_job"

class ConfiguratorTest < TestCase
  def test_builds_pipeline_from_yaml
    pipeline = config.pipeline

    assert_equal LIST, pipeline.source_url
    assert_equal %i[external_id title url published_on image_url], pipeline.fields.map(&:name)
    assert_equal [{ format: :json, path: "output/items.json" }], pipeline.exports
    assert_same pipeline, PipelineValidator.new(pipeline).validate!
  end

  def test_reports_all_missing_parameters_at_once
    data = settings
    data["source"].delete("url")
    data.delete("database")
    message = assert_raises(ConfigurationError) { config(data) }.message

    assert_includes message, "source.url"
    assert_includes message, "database.path"
  end

  def test_rejects_invalid_values
    data = settings
    data["http"]["timeout"] = "long"
    data["application"]["log_level"] = "loud"
    message = assert_raises(ConfigurationError) { config(data) }.message

    assert_includes message, "http.timeout"
    assert_includes message, "log_level"
  end

  def test_reports_missing_and_broken_files
    assert_raises(ConfigurationError) { Configurator.load("missing.yml") }
    in_tmpdir do
      File.write("broken.yml", "a: [1, 2")
      assert_raises(ConfigurationError) { Configurator.load("broken.yml") }
    end
  end

  def test_environment_switches_storage
    assert_equal :mongodb, config(env: { "DATABASE_ADAPTER" => "mongodb" }).pipeline.storage[:adapter]
    assert_equal :sqlite, config(env: { "DATABASE_ADAPTER" => "" }).pipeline.storage[:adapter]
  end
end

class EngineTest < TestCase
  def run_engine(data = settings)
    Engine.new(config(data), logger: logger).run
  end

  def test_full_cycle_and_repeated_run
    stub_site
    in_tmpdir do
      report = run_engine
      exported = JSON.parse(File.read("output/items.json"))

      assert_equal 3, report.collected
      assert_equal 2, report.accepted # запис 2024 року відкинув фільтр
      assert_equal 2, report.inserted
      assert_equal %w[potm2608 potm2503], exported.map { |row| row["external_id"] }
      assert_equal [0, 2], run_engine.then { |repeated| [repeated.inserted, repeated.unchanged] }
      assert_equal 2, Engine.new(config, logger: logger).stored_items.size
    end
  end

  def test_log_contains_key_events
    stub_site
    in_tmpdir { run_engine }

    ["Початок виконання", LIST, "Отримано записів: 3", "Збережено записів: 2", "Завершено"].each do |text|
      assert_includes log.string, text
    end
  end

  def test_critical_error_is_logged_and_reported
    stub_request(:get, LIST).to_timeout
    in_tmpdir { assert_raises(NetworkError) { run_engine } }

    assert_includes log.string, "Етап 'парсинг' завершився помилкою"
  end

  def test_exports_every_format
    stub_site
    data = settings
    data["output"]["format"] = %w[json csv yaml]
    in_tmpdir do
      run_engine(data)

      assert_equal "potm2608", CSV.read("output/items.csv", headers: true).first["external_id"]
      assert_equal "potm2608", YAML.safe_load_file("output/items.yml").first["external_id"]
    end
  end
end

class ArchiveMailJobTest < TestCase
  def test_sends_archive_as_attachment
    sent = nil
    in_tmpdir do
      File.binwrite("result.zip", "PK")
      Pony.stub(:mail, ->(options) { sent = options }) do
        ArchiveMailJob.new.perform("result.zip", "student@example.com", "Тема")
      end
    end

    assert_equal "student@example.com", sent[:to]
    assert_equal({ "result.zip" => "PK" }, sent[:attachments])
  end

  def test_missing_archive_fails_so_sidekiq_can_retry
    assert_raises(ExportError) { ArchiveMailJob.new.perform("missing.zip", "a@example.com", "Тема") }
  end
end
