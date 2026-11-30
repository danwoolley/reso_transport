source 'https://rubygems.org'

git_source(:github) { |repo_name| "https://github.com/#{repo_name}" }

# Specify your gem's dependencies in reso_transport.gemspec
gemspec

# Development only: version 3 needs Ruby 3.2, and CI also runs Ruby 3.1
gem 'connection_pool', '< 3'
# RuboCop's dependencies: these versions are the last that run on Ruby 3.1
gem 'parallel', '< 2'
gem 'prism', '< 2'
