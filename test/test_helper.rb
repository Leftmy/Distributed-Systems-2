# frozen_string_literal: true

require "minitest/autorun"
require "webmock/minitest"
require "stringio"
require "tmpdir"
require_relative "../lib/web_data_collector"

WebMock.disable_net_connect!(allow_localhost: false)

module TestSupport
  include WebDataCollector

  BASE = "https://esawebb.org"
  LIST = "#{BASE}/images/potm/"

  def fixture(name)
    File.read(File.join(__dir__, "fixtures", name))
  end

  def stub_html(url, body)
    stub_request(:get, url).to_return(body: body, headers: { "Content-Type" => "text/html; charset=utf-8" })
  end

  def stub_site
    stub_html(LIST, fixture("list_page1.html"))
    stub_html("#{LIST}page/2/", fixture("list_page2.html"))
    stub_html(%r{\Ahttps://esawebb\.org/images/potm\d+a/\z}, fixture("detail.html"))
    stub_request(:get, %r{\Ahttps://cdn\.example\.com/}).to_return(body: "JPEG", headers: { "Content-Type" => "image/jpeg" })
  end

  def log
    @log ||= StringIO.new
  end

  def logger
    @logger ||= ::Logger.new(log)
  end

  def settings
    YAML.safe_load_file(File.join(__dir__, "../config/settings.yml"), permitted_classes: [Date]).tap do |data|
      data["http"].merge!("delay" => 0, "retries" => 0, "respect_robots" => false)
    end
  end

  def config(data = settings, env: {})
    Configurator.new(data, env: env)
  end

  def http(**options)
    HttpClient.new(**config.http_options, logger: logger, **options)
  end

  # Виконує блок у тимчасовому каталозі, щоб не чіпати data/ та output/.
  def in_tmpdir(&block)
    Dir.mktmpdir { |dir| Dir.chdir(dir, &block) }
  end
end

class TestCase < Minitest::Test
  include TestSupport
end
