# frozen_string_literal: true

require "fileutils"
require "zip"

module WebDataCollector
  module Archiver
    def self.create(path, files)
      FileUtils.mkdir_p(File.dirname(path))
      FileUtils.rm_f(path)
      Zip::File.open(path, create: true) do |zip|
        files.each { |name, source| zip.add(name, source) }
      end
      path
    rescue Zip::Error, SystemCallError => e
      raise ExportError, "Не вдалося створити архів #{path}: #{e.message}"
    end
  end
end
