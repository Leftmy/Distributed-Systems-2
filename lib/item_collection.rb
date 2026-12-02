# frozen_string_literal: true

module WebDataCollector
  class ItemCollection
    include Enumerable

    def self.sample(count)
      new((1..count).map { |seed| Item.sample(seed: seed) })
    end

    def initialize(items = [])
      @items = []
      items.each { |item| add(item) }
    end

    def add(item)
      raise ArgumentError, "Очікується Item, отримано #{item.class}" unless item.is_a?(Item)

      @items << item
      self
    end
    alias << add

    def delete(item)
      @items.delete(item)
    end

    def each(&block)
      return enum_for(:each) { size } unless block

      @items.each(&block)
      self
    end

    def size
      @items.size
    end
    alias length size

    def empty?
      @items.empty?
    end

    # Пошук: where(constellation: "Leo", title: /galaxy/i, distance_ly: 0..1000)
    def where(**conditions)
      select { |item| conditions.all? { |name, expected| expected === item[name] } }
    end

    def find_by(**conditions)
      find { |item| conditions.all? { |name, expected| expected === item[name] } }
    end

    def select(&block)
      return enum_for(:select) unless block

      self.class.new(@items.select(&block))
    end
    alias filter select

    def reject(&block)
      return enum_for(:reject) unless block

      self.class.new(@items.reject(&block))
    end

    def sort_by_field(name, order: :asc)
      present, missing = @items.partition { |item| !item[name].nil? }
      sorted = present.sort_by { |item| item[name] }
      sorted.reverse! if order.to_sym == :desc
      self.class.new(sorted + missing)
    end

    def uniq_by(name)
      self.class.new(@items.uniq { |item| item[name] })
    end

    def to_export
      @items.map(&:serialize)
    end

    def inspect
      "#<ItemCollection size=#{size}>"
    end
  end
end
