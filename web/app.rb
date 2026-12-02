# frozen_string_literal: true

require "sinatra/base"
require "erubi"
require_relative "../lib/web_data_collector"
require_relative "../lib/results_reader"
require_relative "scrape_runner"

module WebDataCollector
  class WebApp < Sinatra::Base
    STATUSES = {
      "queued" => "у черзі", "sent" => "прийнято SMTP-сервером", "retrying" => "помилка, буде повтор",
      "failed" => "не доставлено", "not_queued" => "черга недоступна"
    }.freeze

    set :root, __dir__
    set :erb, escape_html: true
    set :show_exceptions, false
    set :raise_errors, false
    set :host_authorization, permitted_hosts: %w[localhost 127.0.0.1]
    set :images_path, "output/images"
    set :runner, ScrapeRunner.new
    set :mailpit_url, ENV.fetch("MAILPIT_URL", "http://localhost:8025")

    helpers do
      def reader
        @reader ||= ResultsReader.new(Configurator.load("config/settings.yml").fetch("database.path"))
      end

      def busy!
        halt 409, erb(:error, locals: { message: "Збір ще триває, зачекайте" })
      end

      def param(name)
        params[name].is_a?(String) ? params[name].strip : ""
      end

      def web_link?(value)
        value.to_s.match?(%r{\Ahttps?://}i)
      end

      def image_source(row)
        url = row["image_url"]
        return unless web_link?(url)

        name = File.basename(url.split("?").first)
        File.file?(File.join(settings.images_path, name)) ? "/images/#{Rack::Utils.escape_path(name)}" : url
      end

      def display(name, value)
        case name
        when "distance_ly" then value.to_s.reverse.scan(/\d{1,3}/).join(" ").reverse
        when "collected_at" then time(value)
        else value
        end
      end

      def time(value)
        value.to_s.sub("T", " ").sub("Z", " UTC")
      end
    end

    before do
      origin = request.env["HTTP_ORIGIN"]
      halt 403, "Запит з іншого сайту відхилено" if request.post? && origin && origin != request.base_url
    end

    get "/" do
      @tables = reader.tables
      @table = param("table")
      @table = @tables.include?("webb_galaxies") ? "webb_galaxies" : @tables.first if @table.empty?
      halt 404, erb(:error, locals: { message: "Таблицю не знайдено" }) if @table && !@tables.include?(@table)

      @rows = @table ? reader.rows(@table) : []
      @columns = @rows.first.to_h.keys
      @sort = [param("sort"), "published_on"].find { |name| @columns.include?(name) } || @columns.first
      @descending = param("order") != "asc"
      @found = ResultsReader.select(@rows, search: param("q"), constellation: param("constellation"),
                                           category: param("category"), sort: @sort, descending: @descending)
      erb :results
    end

    post "/scrape" do
      halt 400, erb(:error, locals: { message: "Невідоме джерело" }) unless ScrapeRunner::SOURCES.key?(param("source"))

      settings.runner.start(param("source")) || busy!
      redirect to("/"), 303
    end

    post "/delete" do
      halt 404, erb(:error, locals: { message: "Таблицю не знайдено" }) unless reader.tables.include?(param("table"))

      settings.runner.when_idle { reader.drop(param("table")) } || busy!
      redirect to("/"), 303
    end

    get "/deliveries" do
      @deliveries = DeliveryLog.new.all
      erb :deliveries
    end

    get "/images/:name" do
      path = File.join(settings.images_path, File.basename(params["name"]))
      halt 404 unless ImageDownloader::EXTENSIONS.include?(File.extname(path).downcase) && File.file?(path)

      send_file File.expand_path(path)
    end

    error WebDataCollector::Error do
      status 500
      erb :error, locals: { message: env["sinatra.error"].message }
    end
  end
end
