# frozen_string_literal: true

require_relative "test_helper"

class FieldRuleTest < TestCase
  def extract(html, **options)
    FieldRule.new(name: :value, selector: "p", **options).extract(Nokogiri::HTML(html), "https://example.com/a/")
  end

  def test_converts_types
    assert_equal "two words", extract("<p> two \n words </p>")
    assert_equal 4298, extract("<p>4298 x 4335 px</p>", pattern: /(\d+) x/, type: :integer)
    assert_equal Date.new(2026, 8, 27), extract("<p>27 August 2026</p>", type: :date)
    assert_equal "https://example.com/img/1", extract("<p data-u='/img/1'></p>", attribute: "data-u", type: :url)
    assert_equal "a, b", extract("<p>a</p><p>b</p>", multiple: true)
  end

  def test_converts_light_years
    assert_equal 25_000_000, extract("<p>25 million light years</p>", type: :light_years)
    assert_equal 161_000, extract("<p>161 000 light-years</p>", type: :light_years)
    assert_equal 1_500_000_000, extract("<p>1.5 billion light years</p>", type: :light_years)
    assert_nil extract("<p>z=0.5 (redshift)</p>", type: :light_years)
  end

  def test_missing_or_invalid_values_become_nil
    assert_nil extract("<div></div>")
    assert_nil extract("<p>soon</p>", type: :date)
    assert_nil extract("<p>javascript:alert(1)</p>", type: :url)
  end
end

class SimpleWebsiteParserTest < TestCase
  def parse(pipeline = config.pipeline, **options)
    SimpleWebsiteParser.new(http: http, logger: logger, threads: 2, **options).parse(pipeline)
  end

  def test_collects_items_from_all_pages
    stub_site
    items = parse

    assert_instance_of ItemCollection, items
    assert_equal %w[potm2608 potm2401 potm2503], items.map(&:external_id)
    assert_equal "Striking star clusters", items.first.title
    assert_equal "#{BASE}/images/potm2608a/", items.first.url
    assert_equal Date.new(2026, 8, 27), items.first.published_on
    assert_includes log.string, "Картку пропущено, немає полів: title"
  end

  def test_respects_max_pages
    stub_site
    pipeline = config.pipeline
    pipeline.max_pages = 1

    assert_equal 2, parse(pipeline).size
    assert_not_requested :get, "#{LIST}page/2/"
  end

  def test_detail_failure_keeps_the_record
    stub_site
    stub_request(:get, "#{BASE}/images/potm2401a/").to_return(status: 404)
    pipeline = config.pipeline
    pipeline.detail_url_field = :url
    pipeline.detail_fields << FieldRule.new(name: :constellation, selector: "th:contains('Constellation:') + td")

    assert_equal ["Leo", nil, "Leo"], parse(pipeline).map(&:constellation)
    assert_includes log.string, "Деталі запису не отримано"
  end

  def test_reports_changed_structure
    stub_html(LIST, "<html><body><h1>New design</h1></body></html>")

    assert_match(/структура сторінки змінилася/, assert_raises(ParsingError) { parse }.message)
  end

  def test_reports_network_errors
    stub_request(:get, LIST).to_timeout
    assert_raises(NetworkError) { parse }

    stub_request(:get, LIST).to_return(status: 403)
    assert_match(/403/, assert_raises(NetworkError) { parse }.message)
  end

  def test_rejects_non_html_response
    stub_request(:get, LIST).to_return(body: "{}", headers: { "Content-Type" => "application/json" })

    assert_raises(ParsingError) { parse }
  end

  def test_failure_of_second_page_keeps_first
    stub_site
    stub_request(:get, "#{LIST}page/2/").to_return(status: 404)

    assert_equal 2, parse.size
  end
end

class HttpClientTest < TestCase
  def test_retries_temporary_errors
    stub_request(:get, LIST).to_return({ status: 503 }, { body: "<p>ok</p>", headers: { "Content-Type" => "text/html" } })

    assert_equal "ok", http(retries: 1).get_page(LIST).at_css("p").text
  end

  def test_respects_robots_txt
    stub_request(:get, "#{BASE}/robots.txt").to_return(body: "User-agent: *\nDisallow: /images/",
                                                       headers: { "Content-Type" => "text/plain" })

    assert_match(/robots.txt/, assert_raises(NetworkError) { http(respect_robots: true).get(LIST) }.message)
  end

  def test_unreachable_host_is_not_reported_as_forbidden
    stub_request(:get, "#{BASE}/robots.txt").to_raise(SocketError)

    assert_match(/сервер недоступний/, assert_raises(NetworkError) { http(respect_robots: true).get(LIST) }.message)
  end

  def test_rate_limiter_is_shared_between_threads
    limiter = RateLimiter.new(0.05)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    Array.new(4) { Thread.new { limiter.wait } }.each(&:join)

    assert_operator Process.clock_gettime(Process::CLOCK_MONOTONIC) - started, :>=, 0.15
  end
end

class WorkerPoolTest < TestCase
  def test_keeps_order_and_isolates_errors
    results = WorkerPool.new(3).map([1, 2, 0, 4]) { |number| 8 / number }

    assert_equal [8, 4, nil, 2], results.map(&:value)
    assert_instance_of ZeroDivisionError, results[2].error
  end

  def test_runs_in_parallel
    threads = WorkerPool.new(3).map(1..3) { sleep(0.05) && Thread.current }.map(&:value)

    assert_equal 3, threads.uniq.size
  end
end
