# frozen_string_literal: true

require "bundler/setup"
require "optparse"
require_relative "lib/web_data_collector"

options = { config: "config/settings.yml" }
parser = OptionParser.new do |opts|
  opts.banner = "Використання: ruby main.rb [параметри]"
  opts.on("-c", "--config FILE", "файл конфігурації (типово config/settings.yml)") { |value| options[:config] = value }
  opts.on("-d", "--dsl FILE", "виконати конвеєри з DSL-файлу") { |value| options[:dsl] = value }
  opts.on("-l", "--list", "показати записи зі сховища") { options[:list] = true }
end

begin
  parser.parse!
  config = WebDataCollector::Configurator.load(options[:config])
  engine = WebDataCollector::Engine.new(config)

  if options[:list]
    items = engine.stored_items
    items.each { |item| puts item }
    puts "Усього: #{items.size}"
  elsif options[:dsl]
    reports = WebDataCollector::PipelineRunner.new(config, engine: engine).run_file(options[:dsl])
    puts reports.join("\n\n")
  else
    puts engine.run
  end
rescue OptionParser::ParseError => e
  abort "#{e.message}\n#{parser}"
rescue WebDataCollector::Error => e
  abort "Помилка: #{e.message}"
end
