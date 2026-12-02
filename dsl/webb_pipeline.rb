# frozen_string_literal: true

# Галактики, які зняв телескоп James Webb: від списку до архіву з фото.
pipeline "Галактики James Webb" do
  source "https://esawebb.org/images/potm/",
         next_page: ".prev-next a:contains('Next')",
         max_pages: 3

  extract do
    item "div.col-lg-4:has(.news-wrapper)"

    field :external_id, selector: ".news-id", pattern: /\A\S+/, required: true
    field :title, selector: ".news-title", required: true
    field :url, selector: "a", attribute: :href, type: :url, required: true
    field :published_on, selector: ".news-teaser-potm strong", type: :date
    field :image_url, selector: ".news-image img", attribute: :src, type: :url

    # Ці поля є лише на сторінці конкретного знімка
    details from: :url do
      field :object_name, selector: "th:contains('Name:') + td"
      field :constellation, selector: "th:contains('Constellation:') + td"
      field :distance_ly, selector: "th:contains('Distance:') + td", type: :light_years
      field :categories, selector: "th:contains('Category:') + td a", multiple: true
      field :width_px, selector: "th:contains('Size:') + td", pattern: /(\d+) x/, type: :integer
      field :credit, selector: ".credit"
    end
  end

  filter(:categories) { |value| value.to_s.include?("Galaxies") }
  filter { |image| image.published_on && image.published_on.year >= 2023 }

  unique_by :external_id
  sort_by :published_on, order: :desc

  save_to :sqlite, table: "webb_galaxies"

  export :json, path: "output/webb_galaxies.json"
  export :csv, path: "output/webb_galaxies.csv"
  export :yaml, path: "output/webb_galaxies.yml"

  download_images :image_url, to: "output/images"
  archive "output/webb_galaxies.zip"
  send_archive to: "dmytruk.oleh.o@chnu.edu.ua"
end
