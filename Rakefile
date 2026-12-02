# frozen_string_literal: true

require "rake/testtask"

Rake::TestTask.new(:test) do |task|
  task.libs << "test"
  task.pattern = "test/**/*_test.rb"
  task.warning = false
end

desc "Зібрати дані за config/settings.yml"
task(:run) { ruby "main.rb" }

desc "Виконати DSL-конвеєр: rake dsl[dsl/webb_pipeline.rb]"
task(:dsl, [:file]) { |_, args| ruby "main.rb", "--dsl", args[:file] || "dsl/webb_pipeline.rb" }

desc "Показати збережені записи"
task(:list) { ruby "main.rb", "--list" }

task default: :test
