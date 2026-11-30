module ResoTransport
  # Faraday middleware: sends a request again when the server says it is busy
  # or throttling (HTTP 429, 502, 503 or 504 by default).
  #
  # It waits as long as the server's Retry-After header asks; without one it
  # waits 1, 2, 4... seconds. Either way never longer than :max_wait. When the
  # retries run out, the last response is returned as it is, so callers see
  # the same RequestError they would have without retrying.
  #
  # Options:
  #   max:      how many times to try again (default 3; 0 turns retrying off)
  #   statuses: the HTTP statuses worth retrying
  #   max_wait: the longest single wait, in seconds (default 30)
  #   on_retry: called before each wait with
  #             { attempt:, max:, status:, wait:, method:, url: }
  #   sleeper:  called with the seconds to wait (default: sleep)
  class Retry < Faraday::Middleware
    DEFAULTS = {
      max: 3,
      statuses: [429, 502, 503, 504].freeze,
      max_wait: 30,
      on_retry: nil,
      sleeper: ->(seconds) { sleep(seconds) }
    }.freeze

    # The options hash for a client's `retries:` setting: true or nil for the
    # defaults, false to turn retrying off, or a hash of overrides.
    def self.options_for(setting)
      case setting
      when nil, true then DEFAULTS
      when false then DEFAULTS.merge(max: 0)
      when Hash
        unknown = setting.keys.map(&:to_sym) - DEFAULTS.keys
        raise ArgumentError, "unknown retries option(s): #{unknown.join(', ')}" if unknown.any?

        DEFAULTS.merge(setting.transform_keys(&:to_sym))
      else
        raise ArgumentError, "retries must be true, false or a Hash, not #{setting.inspect}"
      end
    end

    # Seconds to wait before retry number `attempt` (1 for the first)
    def self.wait_for(headers, attempt, max_wait, now: Time.now)
      value = retry_after(headers).to_s.strip
      seconds = if value.match?(/\A\d+\z/)
                  value.to_i
                elsif !value.empty?
                  begin
                    (Time.httpdate(value) - now).ceil
                  rescue ArgumentError
                    nil
                  end
                end
      seconds = 2**(attempt - 1) if seconds.nil? || seconds.negative?
      [seconds, max_wait].min
    end

    def self.retry_after(headers)
      (headers || {}).each { |k, v| return v if k.to_s.casecmp?('retry-after') }
      nil
    end

    def initialize(app, options = {})
      super(app)
      @options = DEFAULTS.merge(options || {})
    end

    def call(env)
      body = env.body
      attempt = 0

      loop do
        env.body = body # a retried request sends what the first one did
        response = @app.call(env)
        return response unless retry?(response, attempt)

        attempt += 1
        wait = self.class.wait_for(response.headers, attempt, @options[:max_wait])
        notify_retry(env, response, attempt, wait)
        @options[:sleeper].call(wait)
      end
    end

    private

    def retry?(response, attempt)
      attempt < @options[:max] && @options[:statuses].include?(response.status)
    end

    def notify_retry(env, response, attempt, wait)
      @options[:on_retry]&.call(attempt: attempt, max: @options[:max], status: response.status, wait: wait,
                                method: env.method, url: env.url.to_s)
    end
  end
end
