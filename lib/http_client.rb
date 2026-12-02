# frozen_string_literal: true

require "concurrent"
require "mechanize"
require "openssl"

module WebDataCollector
  class RateLimiter
    def initialize(delay)
      @delay = delay
      @next_at = 0.0
      @mutex = Mutex.new
    end

    def wait
      pause = @mutex.synchronize do
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        start_at = [now, @next_at].max
        @next_at = start_at + @delay
        start_at - now
      end
      sleep(pause) if pause.positive?
    end
  end

  class HttpClient
    RETRYABLE_CODES = %w[429 500 502 503 504].freeze
    CONNECTION_ERRORS = [
      SocketError, SystemCallError, IOError, Timeout::Error, OpenSSL::SSL::SSLError,
      Net::ProtocolError, Net::HTTP::Persistent::Error
    ].freeze

    def initialize(user_agent:, timeout:, delay:, retries:, respect_robots:, logger:)
      @user_agent = user_agent
      @timeout = timeout
      @retries = retries
      @respect_robots = respect_robots
      @logger = logger
      @limiter = RateLimiter.new(delay)
      @agents = Concurrent::ThreadLocalVar.new { build_agent }
    end

    def get(url)
      attempt = 0
      begin
        attempt += 1
        @limiter.wait
        @logger.debug("GET #{url} (спроба #{attempt})")
        @agents.value.get(url)
      rescue Mechanize::ResponseCodeError => e
        retry if RETRYABLE_CODES.include?(e.response_code.to_s) && retry?(url, attempt, e)
        raise NetworkError, "Сервер відповів кодом #{e.response_code} на #{url}"
      rescue Mechanize::RobotsDisallowedError
        error = reset_robots_error(url)
        raise NetworkError, "robots.txt забороняє доступ до #{url}" unless error

        retry if retry?(url, attempt, error)
        raise NetworkError, "Не вдалося отримати robots.txt для #{url}: сервер недоступний"
      rescue *CONNECTION_ERRORS => e
        retry if retry?(url, attempt, e)
        raise NetworkError, "Не вдалося з'єднатися з #{url} (#{e.class})"
      rescue Mechanize::Error => e
        raise NetworkError, "Помилка запиту до #{url}: #{e.message}"
      end
    end

    def get_page(url)
      page = get(url)
      return page if page.is_a?(Mechanize::Page)

      raise ParsingError, "#{url} не є HTML-сторінкою"
    end

    private

    def reset_robots_error(url)
      agent = @agents.value.agent
      error = agent.robots_error(URI(url))
      agent.robots_reset(URI(url)) if error
      error
    end

    def retry?(url, attempt, error)
      return false if attempt > @retries

      @logger.warn("Повтор запиту #{url} після помилки: #{error.class} #{error.message}")
      sleep(0.5 * (2**(attempt - 1)))
      true
    end

    def build_agent
      Mechanize.new do |agent|
        agent.user_agent = @user_agent
        agent.open_timeout = @timeout
        agent.read_timeout = @timeout
        agent.max_history = 1
        agent.robots = @respect_robots
      end
    end
  end
end
