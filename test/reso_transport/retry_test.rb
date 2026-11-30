# Standalone unit test (no live MLS credentials needed):
#   ruby -Ilib test/reso_transport/retry_test.rb
require 'minitest/autorun'
require 'reso_transport'

class RetryTest < Minitest::Test
  API_URL = 'https://api.example.com/odata'.freeze

  def setup
    @waits = []
    @calls = 0
  end

  # A connection whose server answers with each of `responses` in turn, then 200
  def connection(responses, options = {})
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      answer = lambda do |_env|
        status, headers = responses[@calls] || [200, {}]
        @calls += 1
        [status, headers || {}, %({"call":#{@calls}})]
      end
      stub.get("#{API_URL}/Property", &answer)
      stub.post("#{API_URL}/Property", &answer)
    end
    Faraday.new(API_URL) do |f|
      f.use ResoTransport::Retry, { sleeper: ->(s) { @waits << s } }.merge(options)
      f.adapter :test, stubs
    end
  end

  def test_a_busy_server_is_tried_again
    response = connection([[503], [429]]).get('Property')
    assert_equal 200, response.status
    assert_equal '{"call":3}', response.body
    assert_equal [1, 2], @waits, 'waits double each time'
  end

  def test_other_statuses_are_not_retried
    [200, 400, 401, 404, 500].each do |status|
      setup
      assert_equal status, connection([[status]]).get('Property').status
      assert_equal 1, @calls, status
      assert_empty @waits
    end
  end

  def test_gives_up_after_max_and_returns_the_last_response
    response = connection([[503]] * 10).get('Property')
    assert_equal 503, response.status
    assert_equal 4, @calls, 'the first try and 3 more'
    assert_equal [1, 2, 4], @waits
  end

  def test_retry_after_seconds_is_honoured
    connection([[429, { 'Retry-After' => '7' }]]).get('Property')
    assert_equal [7], @waits
  end

  def test_retry_after_is_capped_at_max_wait
    connection([[429, { 'retry-after' => '3600' }]]).get('Property')
    assert_equal [30], @waits
    setup
    connection([[503]] * 3, max_wait: 2).get('Property')
    assert_equal [1, 2, 2], @waits
  end

  def test_wait_for
    r = ResoTransport::Retry
    now = Time.utc(2026, 1, 1, 12, 0, 0)
    assert_equal 20, r.wait_for({ 'Retry-After' => (now + 20).httpdate }, 1, 30, now: now), 'an HTTP date'
    assert_equal 1, r.wait_for({ 'Retry-After' => (now - 20).httpdate }, 1, 30, now: now), 'a date in the past'
    assert_equal 4, r.wait_for({ 'Retry-After' => 'soon' }, 3, 30, now: now), 'nonsense falls back to backoff'
    assert_equal 0, r.wait_for({ 'Retry-After' => '0' }, 1, 30, now: now)
    assert_equal 8, r.wait_for(nil, 4, 30, now: now)
  end

  def test_max_and_statuses_can_be_changed
    assert_equal 503, connection([[503], [503]], max: 1).get('Property').status
    assert_equal 2, @calls
    setup
    assert_equal 200, connection([[500]], statuses: [500]).get('Property').status
    assert_equal 2, @calls
  end

  def test_on_retry_is_told_what_is_happening
    seen = []
    connection([[503], [429, { 'Retry-After' => '5' }]], on_retry: ->(info) { seen << info }).get('Property')
    assert_equal [{ attempt: 1, max: 3, status: 503, wait: 1, method: :get, url: "#{API_URL}/Property" },
                  { attempt: 2, max: 3, status: 429, wait: 5, method: :get, url: "#{API_URL}/Property" }], seen
  end

  def test_a_retried_request_sends_the_same_body
    bodies = []
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.post("#{API_URL}/Property") do |env|
        bodies << env.body
        [bodies.size == 1 ? 503 : 200, {}, 'response']
      end
    end
    conn = Faraday.new(API_URL) do |f|
      f.use ResoTransport::Retry, sleeper: ->(_) {}
      f.adapter :test, stubs
    end
    conn.post('Property', 'request')
    assert_equal %w[request request], bodies
  end

  def test_options_for
    r = ResoTransport::Retry
    assert_equal 3, r.options_for(nil)[:max]
    assert_equal 3, r.options_for(true)[:max]
    assert_equal 0, r.options_for(false)[:max]
    assert_equal 5, r.options_for('max' => 5)[:max]
    assert_equal [429, 502, 503, 504], r.options_for(max: 5)[:statuses]
    assert_raises(ArgumentError) { r.options_for(retrys: 2) }
    assert_raises(ArgumentError) { r.options_for(5) }
  end

  def client(options = {})
    ResoTransport::Client.new({ endpoint: API_URL, logger: Logger.new(File::NULL),
                                authentication: { access_token: 't' } }.merge(options))
  end

  def test_client_retries_by_default_and_signs_each_try
    handlers = client.connection.builder.handlers
    assert_operator handlers.index(ResoTransport::Retry), :<, handlers.index(ResoTransport::Authentication::Middleware),
                    'retrying wraps authentication, so each try is authorized afresh'
  end

  def test_client_retries_can_be_turned_off
    c = client(retries: false, adapter: [:test, Faraday::Adapter::Test::Stubs.new do |s|
      s.get("#{API_URL}/Property") do
        @calls += 1
        [503, {}, '']
      end
    end])
    assert_equal 503, c.connection.get('Property').status
    assert_equal 1, @calls
  end

  def test_client_gives_up_with_the_usual_request_error
    stubs = Faraday::Adapter::Test::Stubs.new do |s|
      s.get("#{API_URL}/$metadata") do
        @calls += 1
        [503, {}, 'busy']
      end
    end
    c = client(adapter: [:test, stubs], retries: { max: 2, sleeper: ->(s) { @waits << s } })
    error = assert_raises(ResoTransport::RequestError) { c.resources }
    assert_equal 503, error.response[:status]
    assert_equal 3, @calls
    assert_equal [1, 2], @waits
  end

  def test_timeouts
    assert_equal [10, 60], client.connection.options.to_h.values_at(:open_timeout, :timeout), 'the defaults'
    custom = client(open_timeout: 3, timeout: 20)
    assert_equal [3, 20], custom.connection.options.to_h.values_at(:open_timeout, :timeout)
    assert_equal [nil, nil],
                 client(open_timeout: nil, timeout: nil).connection.options.to_h.values_at(:open_timeout, :timeout)
    override = client(timeout: 20, faraday_options: { request: { timeout: 5 } })
    assert_equal [10, 5], override.connection.options.to_h.values_at(:open_timeout, :timeout), 'faraday_options wins'

    oauth = client(open_timeout: 3, timeout: 20,
                   authentication: { endpoint: 'https://auth.example.com/token', client_id: 'id', client_secret: 's' })
    assert_equal [3, 20], oauth.authentication.connection.options.to_h.values_at(:open_timeout, :timeout),
                 'the token request has them too'
  end
end
