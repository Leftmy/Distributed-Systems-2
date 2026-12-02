# frozen_string_literal: true

require "fileutils"
require "uri"

module WebDataCollector
  class ImageDownloader
    Result = Struct.new(:paths, :failed, keyword_init: true)

    EXTENSIONS = %w[.jpg .jpeg .png .gif .webp].freeze

    def initialize(http:, logger:, threads: 1)
      @http = http
      @logger = logger
      @pool = WorkerPool.new(threads)
    end

    def download(collection, field:, directory:)
      FileUtils.mkdir_p(directory)
      urls = collection.filter_map { |item| item[field] }.uniq
      results = @pool.map(urls) { |url| fetch(url, directory) }
      failed, successful = results.partition(&:error)
      failed.each { |result| @logger.error("Зображення #{result.input}: #{result.error.message}") }
      Result.new(paths: successful.map(&:value), failed: failed.size)
    end

    private

    def fetch(url, directory)
      name = File.basename(URI.parse(url).path).gsub(/[^\w.-]/, "_")
      raise ProcessingError, "непідтримуваний тип файлу" unless EXTENSIONS.include?(File.extname(name).downcase)

      path = File.join(directory, name)
      return path if File.size?(path)

      response = @http.get(url)
      type = response.response["content-type"].to_s
      raise ProcessingError, "сервер повернув не зображення (#{type})" unless type.start_with?("image/")

      File.binwrite(path, response.body)
      path
    end
  end
end
