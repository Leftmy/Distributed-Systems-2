# frozen_string_literal: true

module WebDataCollector
  class ItemFilter
    OPERATORS = {
      present: ->(value, _) { !value.nil? },
      equals: ->(value, expected) { value == expected },
      min: ->(value, expected) { !value.nil? && value >= expected },
      max: ->(value, expected) { !value.nil? && value <= expected },
      matches: ->(value, expected) { value.to_s.match?(Regexp.new(expected, Regexp::IGNORECASE)) }
    }.freeze

    attr_reader :field

    # Фільтр із YAML: { field: published_on, operator: min, value: 2024-01-01 }
    def self.from_config(config)
      raise ConfigurationError, "Фільтр повинен мати параметри field та operator" unless config.is_a?(Hash) && config["field"]

      operator = OPERATORS[config["operator"].to_s.to_sym]
      raise ConfigurationError, "Невідомий оператор фільтра: #{config['operator'].inspect}" unless operator

      new(field: config["field"]) { |value| operator.call(value, config["value"]) }
    end

    def initialize(field: nil, &condition)
      raise ConfigurationError, "Фільтр повинен мати блок з умовою" unless condition

      @field = field&.to_sym
      @condition = condition
    end

    def match?(item)
      @condition.call(field ? item[field] : item) ? true : false
    rescue StandardError => e
      raise ProcessingError, "Помилка у фільтрі #{field ? "поля '#{field}'" : 'записів'} для #{item}: #{e.message}"
    end
  end
end
