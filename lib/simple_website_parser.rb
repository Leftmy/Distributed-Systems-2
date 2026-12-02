# frozen_string_literal: true

require "time"

module WebDataCollector
  class SimpleWebsiteParser
    def initialize(http:, logger:, threads: 1)
      @http = http
      @logger = logger
      @pool = WorkerPool.new(threads)
    end

    def parse(pipeline)
      records = collect_records(pipeline)
      records = add_details(records, pipeline) if pipeline.detail_fields.any?
      raise ParsingError, "Не залишилося жодного запису з обов'язковими полями." if records.empty?

      warn_about_empty_fields(records, pipeline.all_fields)
      collected_at = Time.now.utc.iso8601
      ItemCollection.new(records.map { |record| Item.new(**record, collected_at: collected_at) })
    end

    private

    def collect_records(pipeline)
      cards_found = 0
      records = load_pages(pipeline).flat_map do |page|
        cards = page.css(pipeline.item_selector)
        cards_found += cards.size
        @logger.info("Сторінка #{page.uri}: знайдено карток #{cards.size}")
        cards.filter_map { |card| extract_card(card, pipeline.fields, page.uri.to_s) }
      end

      if cards_found.zero?
        raise ParsingError, "За селектором '#{pipeline.item_selector}' нічого не знайдено. " \
                            "Можливо, структура сторінки змінилася."
      end
      raise ParsingError, "Жодна картка не містить обов'язкових полів. Перевірте селектори." if records.empty?

      records
    end

    def load_pages(pipeline)
      pages = []
      visited = []
      url = pipeline.source_url
      while url && pages.size < pipeline.max_pages && !visited.include?(url)
        visited << url
        page = load_page(url, first: pages.empty?)
        break unless page

        pages << page
        url = next_url(page, pipeline.next_page)
      end
      pages
    end

    def load_page(url, first:)
      @http.get_page(url)
    rescue NetworkError, ParsingError => e
      raise if first

      @logger.error("Пагінацію перервано на #{url}: #{e.message}")
      nil
    end

    def next_url(page, selector)
      href = selector && page.at_css(selector)&.[]("href")
      href && URI.join(page.uri.to_s, href).to_s
    rescue URI::Error
      @logger.warn("Некоректне посилання на наступну сторінку: #{href}")
      nil
    end

    def extract_card(card, fields, base_url)
      record = extract_fields(card, fields, base_url)
      missing = missing_fields(record, fields)
      return record if missing.empty?

      @logger.warn("Картку пропущено, немає полів: #{missing.join(', ')}")
      nil
    end

    def extract_fields(node, fields, base_url)
      fields.to_h { |field| [field.name, field.extract(node, base_url)] }
    end

    def missing_fields(record, fields)
      fields.select { |field| field.required && record[field.name].nil? }.map(&:name)
    end

    def add_details(records, pipeline)
      @logger.info("Завантаження сторінок записів: #{records.size}")
      results = @pool.map(records) { |record| load_details(record, pipeline) }
      blank = pipeline.detail_fields.to_h { |field| [field.name, nil] }

      results.filter_map do |result|
        @logger.error("Деталі запису не отримано: #{result.error.message}") if result.error
        record = result.input.merge(result.value || blank)
        missing = missing_fields(record, pipeline.detail_fields)
        next record if missing.empty?

        @logger.warn("Запис пропущено, на його сторінці немає полів: #{missing.join(', ')}")
        nil
      end
    end

    def load_details(record, pipeline)
      url = record[pipeline.detail_url_field]
      raise ParsingError, "немає адреси сторінки запису" unless url

      page = @http.get_page(url)
      extract_fields(page, pipeline.detail_fields, page.uri.to_s)
    end

    def warn_about_empty_fields(records, fields)
      empty = fields.map(&:name).select { |name| records.all? { |record| record[name].nil? } }
      @logger.warn("Поля порожні в усіх записах: #{empty.join(', ')}") if empty.any?
    end
  end
end
