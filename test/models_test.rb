# frozen_string_literal: true

require_relative "test_helper"

class ItemTest < TestCase
  def test_gives_access_to_attributes
    item = Item.from_hash("title" => "Phantom Galaxy", "distance_ly" => 32)

    assert_equal "Phantom Galaxy", item.title
    assert_equal 32, item["distance_ly"]
    assert_respond_to item, :title
    assert_raises(NoMethodError) { item.unknown }
  end

  def test_rejects_empty_attributes
    assert_raises(ArgumentError) { Item.from_hash({}) }
  end

  def test_compares_by_all_attributes_and_orders_by_title
    first = Item.new(title: "A", url: "1", distance_ly: 1)

    assert_equal first, Item.new(title: "A", url: "1", distance_ly: 1)
    refute_equal first, Item.new(title: "A", url: "1", distance_ly: 2)
    assert_operator first, :<, Item.new(title: "B", url: "0")
    assert_equal 1, [first, Item.new(**first.to_h)].uniq.size
  end

  def test_serializes_dates_and_has_readable_inspect
    item = Item.new(published_on: Date.new(2026, 8, 27))

    assert_equal({ published_on: "2026-08-27" }, item.serialize)
    assert_includes item.inspect, "published_on="
  end

  def test_sample_is_reproducible
    assert_equal Item.sample(seed: 7), Item.sample(seed: 7)
    refute_equal Item.sample(seed: 7), Item.sample(seed: 8)
  end
end

class ItemCollectionTest < TestCase
  def setup
    @near = Item.new(title: "Near", distance_ly: 10)
    @far = Item.new(title: "Far", distance_ly: 900)
    @unknown = Item.new(title: "Unknown", distance_ly: nil)
    @items = ItemCollection.new([@far, @unknown, @near])
  end

  def test_accepts_only_items
    assert_raises(ArgumentError) { @items << { title: "hash" } }
    assert_equal 3, @items.size
  end

  def test_adds_deletes_and_iterates
    @items.delete(@far)

    assert_equal %w[Unknown Near], @items.map(&:title)
  end

  def test_searches_and_filters_without_changing_source
    assert_equal @near, @items.find_by(title: "Near")
    assert_equal [@near], @items.where(distance_ly: 0..100).to_a
    assert_instance_of ItemCollection, @items.select { |item| item.distance_ly }
    assert_equal 3, @items.size
  end

  def test_sorts_with_missing_values_last
    assert_equal [@near, @far, @unknown], @items.sort_by_field(:distance_ly).to_a
    assert_equal [@far, @near, @unknown], @items.sort_by_field(:distance_ly, order: :desc).to_a
  end

  def test_handles_empty_collection
    empty = ItemCollection.new

    assert_empty empty
    assert_empty empty.select { true }
    assert_empty empty.sort_by_field(:title)
    assert_equal [], empty.to_export
    assert_nil empty.find_by(title: "x")
  end
end
