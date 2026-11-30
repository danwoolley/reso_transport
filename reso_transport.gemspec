lib = File.expand_path('lib', __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'reso_transport/version'

Gem::Specification.new do |spec|
  spec.name          = 'reso_transport'
  spec.version       = ResoTransport::VERSION
  spec.authors       = ['Dan Woolley', 'Jon Druse']
  spec.email         = ['danwoolley@gmail.com', 'jon@wrstudios.com']

  spec.summary       = 'A utility for consuming RESO Web API connections'
  spec.description   = 'Supports Trestle, Spark, Bridge Interactive, MLS Grid'
  spec.homepage      = 'https://github.com/danwoolley/reso_transport'
  spec.metadata      = {
    'source_code_uri' => 'https://github.com/danwoolley/reso_transport',
    'changelog_uri' => 'https://github.com/danwoolley/reso_transport/blob/master/CHANGELOG.md',
    'rubygems_mfa_required' => 'true'
  }
  spec.license = 'MIT'

  # The oldest Ruby CI tests
  spec.required_ruby_version = '>= 3.1'

  # Specify which files should be added to the gem when it is released.
  # The `git ls-files -z` loads the files in the RubyGem that have been added into git.
  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    `git ls-files -z`.split("\x0").reject { |f| f.match(%r{^(test|spec|features)/}) }
  end
  spec.bindir        = 'exe'
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  spec.add_dependency 'faraday', '~> 2'
  spec.add_dependency 'faraday-net_http_persistent', '~> 2'
  # Older versions have denial-of-service advisories
  spec.add_dependency 'rexml', '>= 3.4.2'

  spec.add_development_dependency 'bundler', '~> 2'
  # Development gems are held to versions that still run on Ruby 3.1, which CI tests
  spec.add_development_dependency 'minitest', '~> 5'
  spec.add_development_dependency 'minitest-rg'
  spec.add_development_dependency 'rake'
  spec.add_development_dependency 'rubocop', '~> 1.93'
end
