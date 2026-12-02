# frozen_string_literal: true

require "date"

module WebDataCollector
  class Item
    include Comparable

    SAMPLE_CATEGORIES = %w[Galaxies Nebulae Stars Exoplanets].freeze

    attr_reader :attributes

    def self.from_hash(hash)
      new(**hash.to_h.transform_keys(&:to_sym))
    end

    def self.sample(seed: 1, **overrides)
      random = Random.new(seed)
      new(
        external_id: format("sample%04d", seed),
        title: "Sample image #{seed}",
        url: "https://example.com/images/#{seed}/",
        published_on: Date.new(2024, 1, 1) + random.rand(700),
        categories: SAMPLE_CATEGORIES.sample(random: random),
        distance_ly: random.rand(1_000..10_000_000),
        **overrides
      )
    end

    def initialize(**attributes)
      raise ArgumentError, "Item повинен мати хоча б один атрибут" if attributes.empty?

      @attributes = attributes.freeze
    end

    def [](name)
      attributes[name.to_sym]
    end

    def to_h
      attributes.dup
    end

    def serialize
      attributes.transform_values { |value| value.is_a?(Date) ? value.iso8601 : value }
    end

    def <=>(other)
      other.is_a?(Item) ? sort_key <=> other.sort_key : nil
    end

    def ==(other)
      other.is_a?(Item) && attributes == other.attributes
    end
    alias eql? ==

    def hash
      attributes.hash
    end

    def to_s
      "#{self[:title] || self[:name] || 'Item'} (#{self[:url] || '-'})"
    end

    def inspect
      "#<Item #{attributes.map { |name, value| "#{name}=#{value.inspect}" }.join(' ')}>"
    end

    def respond_to_missing?(name, include_private = false)
      attributes.key?(name) || super
    end

    def method_missing(name, *args)
      attributes.key?(name) && args.empty? ? attributes[name] : super
    end

    protected

    def sort_key
      [(self[:title] || self[:name]).to_s, self[:url].to_s]
    end
  end
end
