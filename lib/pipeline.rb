# frozen_string_literal: true

module WebDataCollector
  class Pipeline
    attr_accessor :name, :source_url, :item_selector, :next_page, :max_pages,
                  :detail_url_field, :unique_key, :sort, :storage, :images, :archive_path, :mail_to
    attr_reader :fields, :detail_fields, :filters, :exports

    def initialize(name)
      @name = name
      @max_pages = 1
      @fields = []
      @detail_fields = []
      @filters = []
      @exports = []
    end

    def all_fields
      fields + detail_fields
    end
  end
end
