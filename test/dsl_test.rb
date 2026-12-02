# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/archive_mail_job"

class DslBuilderTest < TestCase
  DEMO = File.join(__dir__, "../dsl/webb_pipeline.rb")

  def build(&block)
    DSL::PipelineBuilder.build("Тест", &block)
  end

  # Мінімальний коректний опис; блок змінює його.
  def valid(&changes)
    pipeline = build do
      source "https://example.com/"
      extract do
        item ".card"
        field :id_code, selector: ".id", required: true
      end
      unique_by :id_code
      save_to :sqlite, table: "cards"
    end
    DSL::PipelineBuilder.new(pipeline, "data/x.sqlite3").instance_eval(&changes) if changes
    pipeline
  end

  def assert_invalid(pattern, pipeline)
    assert_match(pattern, assert_raises(ConfigurationError) { PipelineValidator.new(pipeline).validate! }.message)
  end

  def test_demo_file_keeps_all_parameters
    pipeline = DSL::Loader.new.load_file(DEMO).first

    assert_equal "Галактики James Webb", pipeline.name
    assert_equal [LIST, 3], [pipeline.source_url, pipeline.max_pages]
    assert_equal %i[external_id title url published_on image_url], pipeline.fields.map(&:name)
    assert_equal [:url, 6], [pipeline.detail_url_field, pipeline.detail_fields.size]
    assert_equal [:categories, nil], pipeline.filters.map(&:field)
    assert_equal({ field: :published_on, order: :desc }, pipeline.sort)
    assert_equal({ adapter: :sqlite, table: "webb_galaxies", path: "data/items.sqlite3" }, pipeline.storage)
    assert_equal %i[json csv yaml], pipeline.exports.map { |export| export[:format] }
    assert_equal "output/webb_galaxies.zip", pipeline.archive_path
    assert_same pipeline, PipelineValidator.new(pipeline).validate!
  end

  def test_valid_description_passes
    assert PipelineValidator.new(valid).validate!
  end

  def test_reports_missing_parts_together
    message = assert_raises(ConfigurationError) { PipelineValidator.new(build {}).validate! }.message

    ["адресу джерела", "жодного поля", "save_to", "unique_by"].each { |text| assert_includes message, text }
  end

  def test_validates_source_and_fields
    assert_invalid(/некоректна адреса/, valid { source "ftp://example.com" })
    assert_invalid(/CSS-селектор/, valid { extract { field :a, selector: "div[[" } })
    assert_invalid(/CSS-селектор/, valid { extract { field :a } })
    assert_invalid(/невідомий тип/, valid { extract { field :a, selector: "a", type: :money } })
    assert_invalid(/кілька разів/, valid { extract { field :id_code, selector: "a" } })
    assert_invalid(/зарезервовано/, valid { extract { field :id, selector: "a" } })
    assert_invalid(/невідоме поле 'price'/, valid { filter(:price) { true } })
  end

  def test_validates_storage_and_outputs
    assert_invalid(/сховище 'oracle'/, valid { save_to :oracle, table: "cards" })
    assert_invalid(/назва таблиці/, valid { save_to :sqlite, table: "a; b" })
    assert_invalid(/формат експорту 'xml'/, valid { export :xml, path: "output/a.xml" })
    assert_invalid(/розширення/, valid { export :json, path: "output/a.csv" })
    assert_invalid(/за межі проєкту/, valid { export :json, path: "../a.json" })
    assert_invalid(/потребує архіву/, valid { send_archive to: "a@example.com" })
  end
end

class DslLoaderTest < TestCase
  def load_source(source)
    in_tmpdir do
      File.write("test.rb", source)
      DSL::Loader.new.load_file("test.rb")
    end
  end

  def test_errors_in_file_become_dsl_errors
    ["pipeline 'x' do", "pipeline('x') { sorce 'http://a' }", "pipeline('x') { export :json }",
     "pipeline 'x'", "# порожньо"].each do |source|
      assert_raises(DslError, source) { load_source(source) }
    end
    assert_raises(DslError) { DSL::Loader.new.load_file("missing.rb") }
  end

  def test_several_pipelines_in_one_file_without_global_method
    assert_equal %w[a b], load_source("pipeline('a') {}\npipeline('b') {}").map(&:name)
    refute Object.private_method_defined?(:pipeline)
    refute Object.method_defined?(:pipeline)
  end
end

class PipelineRunnerTest < TestCase
  SOURCE = <<~RUBY
    pipeline "Повний цикл" do
      source "https://esawebb.org/images/potm/", next_page: ".prev-next a:contains('Next')", max_pages: 2
      extract do
        item "div.col-lg-4:has(.news-wrapper)"
        field :external_id, selector: ".news-id", pattern: /\\A\\S+/, required: true
        field :title, selector: ".news-title", required: true
        field :url, selector: "a", attribute: :href, type: :url
        field :published_on, selector: "strong", type: :date
        field :image_url, selector: "img", attribute: :src, type: :url
        details from: :url do
          field :distance_ly, selector: "th:contains('Distance:') + td", type: :light_years
        end
      end
      filter(:published_on) { |date| FILTER }
      unique_by :external_id
      sort_by :title
      save_to :sqlite, table: "webb"
      export :json, path: "output/webb.json"
      download_images :image_url, to: "output/images"
      archive "output/webb.zip"
      send_archive to: "student@example.com"
    end
  RUBY

  def run_dsl(filter)
    File.write("demo.rb", SOURCE.sub("FILTER", filter))
    PipelineRunner.new(config, engine: Engine.new(config, logger: logger)).run_file("demo.rb").first
  end

  def test_full_cycle
    stub_site
    jobs = []
    in_tmpdir do
      report = ArchiveMailJob.stub(:perform_async, ->(*args) { jobs << args && "jid" }) { run_dsl("date.year >= 2025") }
      rows = JSON.parse(File.read("output/webb.json"))
      entries = Zip::File.open("output/webb.zip") { |zip| zip.map(&:name) }

      assert_equal [3, 2, 2], [report.collected, report.accepted, report.total_stored]
      assert_equal ["Spying a spiral", "Striking star clusters"], rows.map { |row| row["title"] }
      assert_equal [25_000_000], rows.map { |row| row["distance_ly"] }.uniq
      assert_equal %w[images/potm2503a.jpg images/potm2608a.jpg webb.json], entries.sort
      assert_equal "output/webb.zip", jobs.first.first
    end
  end

  def test_image_and_queue_failures_do_not_lose_data
    stub_site
    stub_request(:get, "https://cdn.example.com/thumb/potm2503a.jpg").to_return(status: 404)
    in_tmpdir do
      report = ArchiveMailJob.stub(:perform_async, ->(*) { raise "redis down" }) { run_dsl("date.year >= 2025") }

      assert_equal [2, 1, 1], [report.inserted, report.images, report.images_failed]
      assert_includes report.mail, "недоступна"
    end
  end

  def test_filter_error_stops_before_saving
    stub_site
    in_tmpdir do
      assert_match(/published_on/, assert_raises(ProcessingError) { run_dsl("date.unknown") }.message)
      refute File.exist?("data/items.sqlite3")
    end
  end

  def test_invalid_pipeline_makes_no_requests
    in_tmpdir do
      File.write("bad.rb", "pipeline('x') { source 'https://esawebb.org/' }")
      runner = PipelineRunner.new(config, engine: Engine.new(config, logger: logger))

      assert_raises(ConfigurationError) { runner.run_file("bad.rb") }
    end
    assert_not_requested :get, /./
  end
end
