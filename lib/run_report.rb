# frozen_string_literal: true

module WebDataCollector
  RunReport = Struct.new(:name, :source, :collected, :accepted, :inserted, :updated, :unchanged, :total_stored,
                         :exports, :images, :images_failed, :archive, :mail, :duration, keyword_init: true) do
    def to_s
      lines = [
        "Конвеєр:            #{name}",
        "Джерело:            #{source}",
        "Отримано записів:   #{collected}",
        "Пройшли обробку:    #{accepted}",
        "Збережено:          нових #{inserted}, оновлено #{updated}, без змін #{unchanged}",
        "Усього у сховищі:   #{total_stored}"
      ]
      lines << "Зображення:         #{images}, помилок: #{images_failed}" if images
      exports.each { |path| lines << "Експорт:            #{path}" }
      lines << "Архів:              #{archive}" if archive
      lines << "Пошта:              #{mail}" if mail
      lines << "Тривалість:         #{duration.round(1)} с"
      lines.join("\n")
    end
  end
end
