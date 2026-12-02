# Web Data Collector

Ruby-застосунок, який збирає знімки телескопа James Webb з галереї
[ESA/Webb Picture of the Month](https://esawebb.org/images/potm/), фільтрує їх, зберігає в SQLite або MongoDB
та експортує у файли. Процес можна описати в YAML або власною Ruby DSL.

**Про джерело.** Матеріали ESA/Webb мають ліцензію [CC BY 4.0](https://esawebb.org/copyright/) з обов'язковим
зазначенням авторів, тому DSL-конвеєр зберігає поле `credit`. Файлу robots.txt на сайті немає (404); застосунок усе
одно перевіряє його перед запитами. Пауза між запитами - не менше 0.5 с на всі потоки разом.
Персональні дані не збираються, крім опублікованих імен авторів знімків.

## Вимоги

Лише Docker з Docker Compose v2. Ruby 3.3, Bundler і бібліотеки встановлюються в образ під час збирання.

```bash
docker compose build app
docker compose run --rm app ruby -v
```

## Запуск

| Дія | Команда |
|---|---|
| Частина I: збір за `config/settings.yml` | `docker compose run --rm app` |
| Показати збережені записи | `docker compose run --rm app ruby main.rb --list` |
| Частина II: DSL-конвеєр | `docker compose up -d worker`, потім `docker compose run --rm app ruby main.rb --dsl dsl/webb_pipeline.rb` |
| Вебінтерфейс | `docker compose up -d web`, адреса <http://localhost:4567> |
| Тести | `docker compose run --rm test` |
| Зупинити все | `docker compose down` |

Після DSL-запуску лист з архівом з'явиться в локальній скриньці <http://localhost:8025>.
Без `worker` конвеєр теж завершиться, але повідомить, що лист не поставлено в чергу.

### Вебінтерфейс

`docker compose up -d web`, потім <http://localhost:4567>. Доступний тільки з цього комп'ютера.

- **Результати**: таблиці SQLite картками, пошук, фільтри за сузір'ям і категорією, сортування. MongoDB не показується.
- **Кнопки**: повторний збір (YAML або DSL; DSL також надсилає лист, для цього потрібен `worker`), оновлення сторінки,
  видалення вибраної таблиці. Файли в `output/` і журнал доставки кнопка видалення не чіпає.
- **Доставка SMTP**: стан кожного листа, кількість спроб і остання помилка. «Прийнято SMTP-сервером» означає, що сервер
  узяв лист, а не що його прочитав отримувач. Журнал: `data/deliveries.sqlite3`.

Повтори надсилання виконує Sidekiq: до 3 разів зі зростанням паузи.

Завдання Rake: `docker compose run --rm app bundle exec rake run` (також `dsl`, `list`).

Після зміни коду в `lib/`, `web/` або `test/` повторіть `docker compose build app`. Каталоги `config/` і `dsl/`
підключено як томи, тому їх зміни діють одразу.

### Вибір сховища

```bash
docker compose up -d mongo
DATABASE_ADAPTER=mongodb docker compose run --rm app                  # bash
$env:DATABASE_ADAPTER="mongodb"; docker compose run --rm app          # PowerShell
```

У DSL: `save_to :mongodb, table: "webb_galaxies"`.

## Приклад результату

```text
Конвеєр:            Галактики James Webb
Джерело:            https://esawebb.org/images/potm/
Отримано записів:   58
Пройшли обробку:    31
Збережено:          нових 31, оновлено 0, без змін 0
Усього у сховищі:   31
Зображення:         31, помилок: 0
Експорт:            output/webb_galaxies.json
Експорт:            output/webb_galaxies.csv
Експорт:            output/webb_galaxies.yml
Архів:              output/webb_galaxies.zip
Пошта:              завдання 0a02ec2aebb956858d539a8f передано Sidekiq
Тривалість:         46.3 с
```

Повторний запуск: `нових 0, оновлено 0, без змін 31`. Повний файл: [docs/examples/webb_galaxies.json](docs/examples/webb_galaxies.json).

## Конфігурація

`config/settings.yml`:

| Розділ | Призначення |
|---|---|
| `application` | назва, рівень і файл журналу |
| `http` | User-Agent, тайм-аут, пауза, повтори, кількість потоків, перевірка robots.txt |
| `source` | адреса, селектор картки `item`, селектор наступної сторінки, ліміт сторінок |
| `fields` | поля картки |
| `details` | необов'язково: `from` (поле з адресою) і `fields` зі сторінки запису |
| `filters` | `field`, `operator` (`present`, `equals`, `min`, `max`, `matches`), `value` |
| `sort` | `field`, `order` |
| `database` | `adapter`, `path`, `table`, `unique_key` |
| `output` | каталог і `format`: `json`, `csv`, `yaml` або список |

Секрети в репозиторії не зберігаються. Змінні середовища: `DATABASE_ADAPTER`, `MONGO_URL`, `REDIS_URL`,
`SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD`, `MAIL_FROM`.

### Селектори

| Поле | Селектор | Правило |
|---|---|---|
| картка | `div.col-lg-4:has(.news-wrapper)` | один запис |
| `external_id` | `.news-id` | перше слово, унікальний ключ |
| `title` | `.news-title` | текст |
| `url` | `a` | атрибут `href`, абсолютна адреса |
| `published_on` | `.news-teaser-potm strong` | дата |
| `image_url` | `.news-image img` | атрибут `src` |
| `object_name`, `constellation` | `th:contains('Name:') + td`, `th:contains('Constellation:') + td` | сторінка знімка |
| `distance_ly` | `th:contains('Distance:') + td` | `25 million light years` → `25000000` |
| `categories` | `th:contains('Category:') + td a` | усі значення через кому |
| `width_px` | `th:contains('Size:') + td` | ширина з `4298 x 4335 px` |
| `credit` | `.credit` | автори |

## DSL

```ruby
pipeline "Галактики James Webb" do
  source "https://esawebb.org/images/potm/", next_page: ".prev-next a:contains('Next')", max_pages: 3

  extract do
    item "div.col-lg-4:has(.news-wrapper)"
    field :external_id, selector: ".news-id", pattern: /\A\S+/, required: true
    field :url, selector: "a", attribute: :href, type: :url
    details from: :url do
      field :categories, selector: "th:contains('Category:') + td a", multiple: true
    end
  end

  filter(:categories) { |value| value.to_s.include?("Galaxies") }
  unique_by :external_id
  save_to :sqlite, table: "webb_galaxies"
  export :json, path: "output/webb_galaxies.json"
end
```

| Конструкція | Призначення |
|---|---|
| `source url, next_page:, max_pages:` | адреса і пагінація |
| `extract`, `item`, `field`, `details` | картка та поля |
| `filter(:поле) { \|значення\| }`, `filter { \|запис\| }` | відбір |
| `unique_by`, `sort_by поле, order:` | ключ і порядок |
| `save_to :sqlite \| :mongodb, table:, path:` | сховище |
| `export :json \| :csv \| :yaml, path:` | експорт, можна кілька |
| `download_images поле, to:` | завантаження зображень |
| `archive шлях`, `send_archive to:` | ZIP і надсилання поштою |

Параметри `field`: `selector`, `attribute`, `type` (`string`, `integer`, `float`, `date`, `url`, `light_years`),
`pattern`, `required`, `multiple`.

**Фільтрація** виконується після отримання всіх полів і перед збереженням. Кілька фільтрів поєднуються через «і».
Блок отримує вже перетворене значення (або `nil`, якщо його немає на сторінці); запис лишається, коли блок повертає
істинне значення. Виняток у блоці зупиняє конвеєр до запису в базу.

**Безпека.** `eval` рядків не використовується: файл завантажує `Kernel#load`, блоки виконуються в об'єктах-конфігураторах.
Файли можна створювати лише в каталозі проєкту. DSL-файл лишається кодом Ruby, тож запускайте тільки власні файли.

## Структура

```text
main.rb, Rakefile           точка входу і завдання
config/settings.yml         конфігурація
dsl/webb_pipeline.rb        демонстраційний конвеєр
lib/                        item, item_collection, simple_website_parser, database_connector, engine ...
lib/dsl/                    побудова конвеєра з DSL-файлу
lib/exporters/              JSON, CSV, YAML
web/, config.ru             вебінтерфейс (Sinatra)
test/                       тести Minitest (мережу замінено WebMock)
data/, output/, logs/       база, результати, журнал (не потрапляють у Git)
docs/                       звіт і приклад результату
```
