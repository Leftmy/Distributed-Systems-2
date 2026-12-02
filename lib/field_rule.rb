# frozen_string_literal: true

require "date"
require "nokogiri"
require "uri"

module WebDataCollector
  class FieldRule
    TYPES = %i[string integer float date url light_years].freeze
    NAME_FORMAT = /\A[a-z][a-z0-9_]*\z/
    RESERVED_NAMES = %i[id collected_at].freeze
    MULTIPLIERS = { "thousand" => 1_000, "million" => 1_000_000, "billion" => 1_000_000_000 }.freeze

    attr_reader :name, :selector, :attribute, :type, :pattern, :required, :multiple

    def initialize(name:, selector: nil, attribute: nil, type: :string, pattern: nil, required: false, multiple: false)
      @name = name.to_s.to_sym
      @selector = selector
      @attribute = attribute&.to_s
      @type = type.to_s.to_sym
      @pattern = pattern
      @required = required
      @multiple = multiple
    end

    def errors
      found = []
      found << "поле '#{name}': назва має складатися з малих латинських літер, цифр і _" unless name.match?(NAME_FORMAT)
      found << "поле '#{name}': назву зарезервовано" if RESERVED_NAMES.include?(name)
      found << "поле '#{name}': некоректний CSS-селектор #{selector.inspect}" unless self.class.valid_selector?(selector)
      found << "поле '#{name}': невідомий тип '#{type}' (доступні: #{TYPES.join(', ')})" unless TYPES.include?(type)
      found << "поле '#{name}': некоректний регулярний вираз" unless valid_pattern?
      found
    end

    def extract(node, base_url)
      elements = node.css(selector)
      return if elements.empty?

      values = (multiple ? elements.to_a : [elements.first]).filter_map { |element| read(element) }
      values.empty? ? nil : cast(values.join(", "), base_url)
    end

    def self.valid_selector?(selector)
      return false unless selector.is_a?(String) && !selector.strip.empty?

      Nokogiri::HTML("<p></p>").css(selector)
      true
    rescue Nokogiri::SyntaxError
      false
    end

    private

    def valid_pattern?
      pattern.nil? || Regexp.new(pattern).is_a?(Regexp)
    rescue RegexpError, TypeError
      false
    end

    def read(element)
      raw = attribute ? element[attribute] : element.text
      text = raw.to_s.gsub(/[[:space:]]+/, " ").strip
      if pattern
        match = text.match(pattern)
        text = match ? (match[1] || match[0]).strip : ""
      end
      text.empty? ? nil : text
    end

    def cast(text, base_url)
      case type
      when :integer then Integer(text.delete(" ,"), 10)
      when :float then Float(text.delete(" ,"))
      when :date then Date.parse(text)
      when :url then absolute_url(text, base_url)
      when :light_years then light_years(text)
      else text
      end
    rescue ArgumentError, URI::Error
      nil
    end

    def absolute_url(text, base_url)
      uri = URI.join(base_url, text)
      uri.is_a?(URI::HTTP) ? uri.to_s : nil
    end

    # "25 million light years" -> 25000000, "161 000 light-years" -> 161000
    def light_years(text)
      match = text.match(/(\d[\d\s,]*(?:\.\d+)?)\s*(thousand|million|billion)?\s*light/i)
      return unless match

      (match[1].delete(" ,").to_r * MULTIPLIERS.fetch(match[2].to_s.downcase, 1)).round
    end
  end
end
