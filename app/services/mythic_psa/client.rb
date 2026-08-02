require "faraday"

module MythicPsa
  # Thin HTTP client for the MythicPSA API.
  #
  # Handles auth headers, cursor pagination, and resilience against the
  # upstream's documented flakiness (rate limiting, transient 5xx/network
  # errors). Deliberately does not know anything about our local models --
  # it just hands back the JSON bodies MythicPSA returns.
  class Client
    DEFAULT_BASE_URL = "https://mythic-psa-mock.hududocs.com".freeze
    PAGE_LIMIT = 100

    # Statuses worth retrying: rate limited, or the server having a bad day.
    RETRYABLE_STATUSES = [ 429, 500, 502, 503, 504 ].freeze
    MAX_ATTEMPTS = 5
    BASE_BACKOFF_SECONDS = 0.5
    MAX_BACKOFF_SECONDS = 8.0

    # Raised internally to unwind a retryable response through one retry
    # loop iteration; never escapes #get.
    class RetryableCondition < StandardError
      attr_reader :response

      def initialize(message, response)
        super(message)
        @response = response
      end
    end
    private_constant :RetryableCondition

    def initialize(
      base_url: ENV.fetch("MYTHIC_PSA_BASE_URL", DEFAULT_BASE_URL),
      # The test key from the take-home brief is a public fixture for a
      # disposable mock server, not a real secret -- fine as a default so
      # the sync runs out of the box. Override via ENV for anything real.
      api_key: ENV.fetch("MYTHIC_PSA_API_KEY", "mythic_test_key_2026"),
      scenario: ENV["MYTHIC_PSA_SCENARIO"],
      max_attempts: MAX_ATTEMPTS,
      logger: defined?(Rails) ? Rails.logger : nil,
      sleeper: method(:sleep)
    )
      @api_key = api_key
      @scenario = scenario.presence
      @max_attempts = max_attempts
      @logger = logger
      @sleeper = sleeper
      @connection = Faraday.new(url: base_url) do |f|
        f.response :json, content_type: /\bjson$/
        f.adapter Faraday.default_adapter
      end
    end

    # Verifies the API is reachable and the key is valid. Raises
    # MythicPsa::AuthenticationError on failure. Must be called -- and
    # must succeed -- before a sync writes anything.
    def test_connection!
      body = get("/api/v1/me")
      unless body.is_a?(Hash) && body["status"] == "ok"
        raise AuthenticationError, "unexpected response from /api/v1/me: #{body.inspect}"
      end

      body.fetch("account", {})
    end

    # Yields every record from a paginated list endpoint, transparently
    # following `next_cursor` until the API reports there are no more pages.
    #
    # path - e.g. "/api/v1/organizations"
    def each_record(path)
      return enum_for(:each_record, path) unless block_given?

      cursor = nil
      loop do
        page = fetch_page(path, cursor)
        Array(page["data"]).each { |record| yield record }

        cursor = page["next_cursor"]
        break if cursor.blank?
      end
    end

    private

    def fetch_page(path, cursor)
      params = { limit: PAGE_LIMIT }
      params[:cursor] = cursor if cursor.present?
      get(path, params)
    end

    def get(path, params = {})
      attempt = 0

      begin
        attempt += 1
        response = @connection.get(path, params) do |req|
          req.headers["X-Api-Key"] = @api_key
          req.headers["X-Mythic-Scenario"] = @scenario if @scenario
        end
        handle_response!(path, response)
      rescue RetryableCondition => e
        raise TransientApiError.new(
          "giving up on #{path} after #{attempt} attempts: #{e.message}",
          status: e.response&.status
        ) if attempt >= @max_attempts

        delay = retry_delay(e.response, attempt)
        log_retry(path, attempt, e.message, delay)
        @sleeper.call(delay)
        retry
      rescue Faraday::ConnectionFailed, Faraday::TimeoutError => e
        raise TransientApiError.new(
          "giving up on #{path} after #{attempt} attempts: #{e.message}"
        ) if attempt >= @max_attempts

        delay = backoff_delay(attempt)
        log_retry(path, attempt, e.message, delay)
        @sleeper.call(delay)
        retry
      end
    end

    def handle_response!(path, response)
      status = response.status
      body = response.body

      raise RetryableCondition.new("HTTP #{status}", response) if RETRYABLE_STATUSES.include?(status)

      if status == 401 || status == 403
        raise AuthenticationError, error_message(body, "authentication failed (HTTP #{status})")
      end

      # The mock API sometimes reports auth failures as a 200 with an error
      # envelope instead of a proper 401 (observed on /api/v1/me) -- trust
      # the body over the status code, per the API's own docs.
      if body.is_a?(Hash) && body["status"] == "error"
        message = error_message(body, "MythicPSA returned an error for #{path}")
        if message =~ /api key|auth/i
          raise AuthenticationError, message
        else
          raise ApiError.new(message, status: status, body: body)
        end
      end

      if status >= 400
        raise ApiError.new(error_message(body, "HTTP #{status} from #{path}"), status: status, body: body)
      end

      body
    end

    def error_message(body, fallback)
      body.is_a?(Hash) ? (body["message"] || fallback) : fallback
    end

    def retry_delay(response, attempt)
      retry_after = response&.headers && response.headers["Retry-After"]
      return retry_after.to_f if retry_after.present?

      backoff_delay(attempt)
    end

    def backoff_delay(attempt)
      [ BASE_BACKOFF_SECONDS * (2**(attempt - 1)), MAX_BACKOFF_SECONDS ].min
    end

    def log_retry(path, attempt, reason, delay)
      @logger&.warn("[MythicPsa::Client] retrying #{path} (attempt #{attempt}/#{@max_attempts}) after #{reason}; sleeping #{delay}s")
    end
  end
end
