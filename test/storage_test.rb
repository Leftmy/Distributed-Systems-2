# frozen_string_literal: true

require_relative "test_helper"

# Однакові вимоги до обох сховищ.
module StorageContract
  FIELDS = [
    WebDataCollector::FieldRule.new(name: :external_id, selector: "a", required: true),
    WebDataCollector::FieldRule.new(name: :title, selector: "a"),
    WebDataCollector::FieldRule.new(name: :distance_ly, selector: "a", type: :integer)
  ].freeze

  def item(id, title: "Title", distance_ly: 5, collected_at: "2026-01-01T00:00:00Z")
    WebDataCollector::Item.new(external_id: id, title: title, distance_ly: distance_ly, collected_at: collected_at)
  end

  def save(*items)
    @storage.save(WebDataCollector::ItemCollection.new(items)).to_h.values
  end

  def test_saves_and_reads_items
    assert_equal [2, 0, 0], save(item("a"), item("b"))
    assert_equal [item("a"), item("b")], @storage.all.to_a
    assert_equal item("b"), @storage.find("b")
    assert_nil @storage.find("missing")
  end

  def test_repeated_save_does_not_duplicate
    save(item("a"))

    assert_equal [0, 0, 1], save(item("a", collected_at: "2026-02-02T00:00:00Z"))
    assert_equal [0, 1, 0], save(item("a", title: "New"))
    assert_equal 1, @storage.count
    assert_equal "New", @storage.find("a").title
  end

  def test_nil_does_not_erase_saved_value
    save(item("a", distance_ly: 5))
    save(item("a", distance_ly: nil))

    assert_equal 5, @storage.find("a").distance_ly
  end

  def test_item_without_key_is_an_error
    assert_raises(WebDataCollector::StorageError) { save(item(nil)) }
  end
end

class DatabaseConnectorTest < TestCase
  include StorageContract

  def setup
    @dir = Dir.mktmpdir
    @path = File.join(@dir, "nested", "test.sqlite3")
    @storage = open_storage
  end

  def teardown
    @storage.close
    FileUtils.remove_entry(@dir)
  end

  def open_storage(fields: FIELDS, table: "items", path: @path)
    DatabaseConnector.new(path: path, table: table, unique_key: :external_id, fields: fields)
  end

  def test_values_are_passed_as_parameters
    text = %q|x'); DROP TABLE "items"; --|
    save(item("a", title: text))

    assert_equal text, @storage.find("a").title
  end

  def test_rejects_unsafe_table_name
    assert_raises(StorageError) { open_storage(table: %q(items"; DROP TABLE items)) }
  end

  def test_failed_save_is_rolled_back
    assert_raises(StorageError) { save(item("a"), item(nil)) }
    assert_equal 0, @storage.count
  end

  def test_adds_column_for_new_field
    save(item("a"))
    @storage.close
    @storage = open_storage(fields: FIELDS + [FieldRule.new(name: :credit, selector: "a")])

    assert_nil @storage.find("a").credit
  end

  def test_reports_unusable_file
    path = File.join(@dir, "broken.sqlite3")
    File.write(path, "not a database " * 100)

    assert_match(/SQLite/, assert_raises(StorageError) { open_storage(path: path) }.message)
  end
end

class MongoConnectorTest < TestCase
  include StorageContract

  def setup
    skip "TEST_MONGO_URL не задано" unless ENV["TEST_MONGO_URL"]
    client = Mongo::Client.new(ENV["TEST_MONGO_URL"], logger: ::Logger.new(File::NULL))
    client[:items].drop
    client.close
    @storage = MongoConnector.new(url: ENV["TEST_MONGO_URL"], table: "items", unique_key: :external_id, fields: FIELDS)
  end

  def teardown
    @storage&.close
  end
end
