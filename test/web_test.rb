# frozen_string_literal: true

require_relative "test_helper"
require_relative "../lib/archive_mail_job"
require_relative "../web/app"

class DeliveryLogTest < TestCase
  DETAILS = { recipient: "a@example.com", subject: "Тема", archive: "a.zip" }.freeze

  def job(id)
    File.binwrite("a.zip", "PK")
    ArchiveMailJob.new.tap { |job| job.jid = id }
  end

  def test_tracks_retry_then_success
    in_tmpdir do
      deliveries = DeliveryLog.new
      deliveries.queued("1", **DETAILS)
      deliveries.attempt("1", error: "timeout", **DETAILS)
      assert_equal ["retrying", 1, "timeout"], deliveries.all.first.values_at("status", "attempts", "error")

      deliveries.attempt("1", **DETAILS)
      deliveries.queued("1", **DETAILS)
      assert_equal [["sent", 2, nil]], deliveries.all.map { |row| row.values_at("status", "attempts", "error") }
    end
  end

  def test_job_records_failure_and_exhaustion
    in_tmpdir do
      Pony.stub(:mail, ->(_) { raise Errno::ECONNREFUSED }) do
        assert_raises(Errno::ECONNREFUSED) { job("7").perform("a.zip", "a@example.com", "Тема") }
      end
      assert_equal "retrying", DeliveryLog.new.all.first["status"]

      ArchiveMailJob.sidekiq_retries_exhausted_block.call({ "jid" => "7" }, nil)
      assert_equal "failed", DeliveryLog.new.all.first["status"]
    end
  end

  def test_broken_log_does_not_fail_sent_mail
    in_tmpdir do
      File.write("data", "файл замість каталогу")
      sent = 0
      Pony.stub(:mail, ->(_) { sent += 1 }) { job("8").perform("a.zip", "a@example.com", "Тема") }
      assert_equal 1, sent
    end
  end
end

class WebAppTest < TestCase
  def get(path, host: "localhost")
    response = Rack::MockRequest.new(WebApp).get(path, "HTTP_HOST" => host)
    response.body.force_encoding("UTF-8")
    response
  end

  def with_config
    in_tmpdir do
      FileUtils.mkdir_p(%w[config output/images])
      File.write("config/settings.yml", YAML.dump(settings))
      yield
    end
  end

  # Один із записів містить HTML і небезпечне посилання.
  def with_site
    with_config do
      fields = %i[external_id title url constellation].map { |name| FieldRule.new(name: name, selector: "p") }
      fields << FieldRule.new(name: :distance_ly, selector: "p", type: :integer)
      storage = DatabaseConnector.new(path: "data/items.sqlite3", table: "items", unique_key: "external_id", fields: fields)
      storage.save([
        Item.new(external_id: "a", title: "<script>x", url: "javascript:alert(1)", constellation: "Leo", distance_ly: 900),
        Item.new(external_id: "b", title: "Spiral", url: "https://example.com/b", constellation: "Virgo", distance_ly: 25_000_000),
        Item.new(external_id: "c", title: "Unknown", url: "https://example.com/c", constellation: "Virgo")
      ])
      storage.close
      yield
    end
  end

  def test_shows_escaped_results
    with_site do
      body = get("/").body
      assert_includes body, "&lt;script&gt;x"
      refute_includes body, "<script>"
      refute_includes body, "javascript:"
      assert_includes body, "25 000 000"
    end
  end

  def test_filters_and_sorts
    with_site do
      body = get("/?constellation=Virgo&sort=distance_ly&order=asc").body
      assert_includes body, "Знайдено 2 із 3"
      assert_operator body.index(">Spiral<"), :<, body.index(">Unknown<")
      assert_includes get("/?q=SPIRAL").body, "Знайдено 1 із 3"
      assert_equal 200, get("/?q[]=1&sort=nope").status
    end
  end

  def test_rejects_unknown_table_file_and_host
    with_site do
      assert_equal 404, get("/?table=nope").status
      File.write("output/images/a.txt", "secret")
      assert_equal 404, get("/images/a.txt").status
      assert_equal 404, get("/images/..%2F..%2Fconfig%2Fsettings.yml").status
      assert_equal 403, get("/", host: "evil.example").status
    end
  end

  def post(path, params, **headers)
    Rack::MockRequest.new(WebApp).post(path, { "HTTP_HOST" => "localhost", params: params }.merge(headers.transform_keys(&:to_s)))
  end

  def with_runner(runner)
    original = WebApp.runner
    WebApp.set :runner, runner
    yield
  ensure
    WebApp.set :runner, original
  end

  def test_deletes_only_selected_table
    with_site do
      assert_equal 404, post("/delete", { table: "nope" }).status
      assert_equal 403, post("/delete", { table: "items" }, HTTP_ORIGIN: "https://evil.example").status
      assert_includes get("/").body, "із 3"
      assert_equal 303, post("/delete", { table: "items" }, HTTP_ORIGIN: "http://localhost").status
      assert_includes get("/").body, "База порожня"
    end
  end

  def test_scrape_button_runs_one_job_at_a_time
    gate = Queue.new
    runner = ScrapeRunner.new("yaml" => -> { gate.pop })
    with_site do
      with_runner(runner) do
        assert_equal 400, post("/scrape", { source: "../x" }).status
        assert_equal 303, post("/scrape", { source: "yaml" }).status
        assert_includes get("/").body, "Триває збір"
        assert_equal 409, post("/scrape", { source: "yaml" }).status
        assert_equal 409, post("/delete", { table: "items" }).status
        gate << "Готово!"
        Timeout.timeout(5) { sleep 0.01 while runner.running? }
        assert_includes get("/").body, "Готово!"
      end
    end
  end

  def test_scrape_errors_are_shown
    runner = ScrapeRunner.new("yaml" => -> { raise NetworkError, "немає мережі" })
    runner.start("yaml").join

    refute runner.running?
    assert_equal "Помилка: немає мережі", runner.message
  end

  def test_shows_deliveries
    with_config do
      assert_includes get("/deliveries").body, "Надсилань ще не було"
      DeliveryLog.new.attempt("1", recipient: "a@example.com", subject: "Тема", archive: "a.zip")
      assert_includes get("/deliveries").body, "прийнято SMTP-сервером"
    end
  end

  def test_empty_database
    with_config { assert_includes get("/").body, "База порожня" }
  end
end
