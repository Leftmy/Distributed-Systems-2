# bullseye (glibc 2.31) працює і зі старими версіями Docker Engine (< 20.10.10)
FROM ruby:3.3-bullseye

WORKDIR /app
ENV LANG=C.UTF-8 BUNDLE_FROZEN=true

COPY Gemfile Gemfile.lock ./
RUN bundle install --jobs 4

COPY . .
RUN mkdir -p data output logs

CMD ["ruby", "main.rb"]
