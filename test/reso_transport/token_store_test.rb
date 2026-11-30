# Standalone unit test (no live MLS credentials needed):
#   ruby -Ilib test/reso_transport/token_store_test.rb
require 'minitest/autorun'
require 'tmpdir'
require 'reso_transport'

class TokenStoreTest < Minitest::Test
  Auth = ResoTransport::Authentication
  TOKEN_URL = 'https://auth.example.com/oauth2/token'.freeze
  API_URL = 'https://api.example.com/odata'.freeze

  def setup
    @dir = Dir.mktmpdir('reso_transport-test')
    @path = File.join(@dir, 'tokens', 'token.json')
    @sign_ins = 0
  end

  def teardown
    FileUtils.remove_entry(@dir)
  end

  # An auth strategy whose token endpoint is stubbed and counts sign-ins
  def auth(store: Auth::FileTokenStore.new(@path), expires_in: 3600)
    auth = Auth::FetchTokenAuth.new(endpoint: TOKEN_URL, client_id: 'id', client_secret: 'secret')
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.post(TOKEN_URL) do
        @sign_ins += 1
        [200, {}, %({"access_token":"token-#{@sign_ins}","expires_in":#{expires_in},"token_type":"Bearer"})]
      end
    end
    auth.instance_variable_set(:@connection, Faraday.new(TOKEN_URL) { |f| f.adapter :test, stubs })
    auth.token_store = store
    auth
  end

  def test_a_new_process_reuses_the_stored_token
    assert_equal 'token-1', auth.ensure_valid_access!.access_token
    assert_equal 'token-1', auth.ensure_valid_access!.access_token, 'a second process'
    assert_equal 1, @sign_ins
  end

  def test_the_token_file_is_private
    auth.ensure_valid_access!
    assert_equal 0o600, File.stat(@path).mode & 0o777
    assert_equal 0o700, File.stat(File.dirname(@path)).mode & 0o777
  end

  def test_an_expired_stored_token_is_replaced
    auth(expires_in: 10).ensure_valid_access! # inside the expiry margin: already unusable
    assert_equal 'token-2', auth.ensure_valid_access!.access_token
    assert_equal 2, @sign_ins
  end

  def test_reset_forgets_the_stored_token
    first = auth
    first.ensure_valid_access!
    first.reset
    refute File.exist?(@path)
    assert_equal 'token-2', first.ensure_valid_access!.access_token
  end

  def test_a_corrupt_or_foreign_file_is_ignored
    FileUtils.mkdir_p(File.dirname(@path))
    ['not json', '[]', '{"access_token":"x"}', '{"access_token":"","expires_at":9999999999}'].each do |content|
      File.write(@path, content)
      assert_nil Auth::FileTokenStore.new(@path).read, content
    end
    assert_equal 'token-1', auth.ensure_valid_access!.access_token
  end

  def test_a_failing_store_never_blocks_signing_in
    broken = Object.new
    def broken.read = raise('down')
    def broken.write(_) = raise('down')
    def broken.clear = raise('down')

    a = auth(store: broken)
    assert_equal 'token-1', a.ensure_valid_access!.access_token
    a.reset
    assert_equal 'token-2', a.ensure_valid_access!.access_token
  end

  def test_without_a_store_every_process_signs_in
    auth(store: nil).ensure_valid_access!
    auth(store: nil).ensure_valid_access!
    assert_equal 2, @sign_ins
  end

  def test_access_round_trips_through_a_hash
    access = Auth::Access.new(access_token: 'abc', token_type: 'Bearer', expires_in: 3600)
    copy = Auth::Access.from_h(JSON.parse(JSON.generate(access.to_h)))
    assert_equal 'abc', copy.access_token
    assert_equal 'Bearer', copy.token_type
    assert_equal access.expires.to_i, copy.expires.to_i
    assert copy.valid?
  end

  def test_expiry_margin
    assert Auth::Access.new(access_token: 'a', expires_in: Auth::Access::EXPIRY_MARGIN + 60).valid?
    refute Auth::Access.new(access_token: 'a', expires_in: Auth::Access::EXPIRY_MARGIN - 5).valid?
  end

  def test_a_rejected_stored_token_is_replaced_and_the_request_retried
    Auth::FileTokenStore.new(@path).write(Auth::Access.new(access_token: 'stale', token_type: 'Bearer',
                                                           expires_in: 3600))
    strategy = auth
    seen = []
    api = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.get("#{API_URL}/Property") do |env|
        seen << env.request_headers['Authorization']
        [seen.size == 1 ? 401 : 200, {}, '{}']
      end
    end
    connection = Faraday.new(API_URL) do |f|
      f.use Auth::Middleware, strategy
      f.adapter :test, api
    end

    assert_equal 200, connection.get('Property').status
    assert_equal ['Bearer stale', 'Bearer token-1'], seen
    assert_equal 'token-1', Auth::FileTokenStore.new(@path).read.access_token
  end

  def test_client_options
    oauth = { endpoint: TOKEN_URL, client_id: 'id', client_secret: 'secret' }
    client = ResoTransport::Client.new(endpoint: API_URL, authentication: oauth, token_store: @path)
    assert_equal @path, client.authentication.token_store.path
    assert_equal Faraday::Adapter::NetHttpPersistent, client.connection.builder.adapter.klass

    static = ResoTransport::Client.new(endpoint: API_URL, authentication: { access_token: 't' }, token_store: @path,
                                       adapter: :net_http)
    assert_nil static.authentication.token_store, 'a static token is never written to the store'
    assert_equal Faraday::Adapter::NetHttp, static.connection.builder.adapter.klass
  end
end
