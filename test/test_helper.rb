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
