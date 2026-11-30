$LOAD_PATH.unshift File.expand_path('../lib', __dir__)
begin
  require 'byebug'
rescue LoadError
  # the debugger is optional
end
require 'reso_transport'
require 'minitest/autorun'
require 'minitest/rg'

require 'yaml'

# Live MLS credentials for the integration tests (see sample_secrets.yml). Without the file,
# e.g. in CI, those tests are skipped and only the ones that need no credentials run.
SECRETS = File.exist?('secrets.yml') ? YAML.load_file('secrets.yml') : {}

# Include in a test class whose tests talk to a real MLS
module LiveTest
  def setup
    skip 'needs secrets.yml with live MLS credentials' if SECRETS.empty?
    super
  end
end

# For tests that need no MLS: a client whose metadata comes from test/fixtures/metadata.xml and
# whose requests are answered by Faraday's test adapter.
#
#   client = offline_client { |stub| stub.get("#{API_URL}/Property") { [200, {}, '{"value":[]}'] } }
module OfflineClient
  API_URL  = 'https://api.example.com/odata'.freeze
  METADATA = File.expand_path('fixtures/metadata.xml', __dir__)

  def offline_client(options = {}, &stubs)
    ResoTransport::Client.new({
      endpoint: API_URL,
      authentication: { access_token: 'test-token' },
      md_file: METADATA,
      logger: Logger.new(File::NULL),
      retries: false,
      adapter: [:test, Faraday::Adapter::Test::Stubs.new(&stubs)]
    }.merge(options))
  end

  def json(body, status = 200)
    [status, { 'Content-Type' => 'application/json' }, JSON.generate(body)]
  end
end
