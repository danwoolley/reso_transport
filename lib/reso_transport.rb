require 'rexml/document'
require 'rexml/streamlistener'
require 'logger'
require 'faraday'
require 'faraday/net_http_persistent'
require 'pathname'
require 'json'
require 'time'

require 'reso_transport/version'
require 'reso_transport/configuration'
require 'reso_transport/authentication'
require 'reso_transport/retry'
require 'reso_transport/client'
require 'reso_transport/resource'
require 'reso_transport/metadata'
require 'reso_transport/metadata_cache'
require 'reso_transport/metadata_parser'
require 'reso_transport/datasystem'
require 'reso_transport/datasystem_parser'
require 'reso_transport/schema'
require 'reso_transport/entity_set'
require 'reso_transport/entity_type'
require 'reso_transport/enum'
require 'reso_transport/property'
require 'reso_transport/query'
require 'reso_transport/errors'

Faraday::Utils.default_space_encoding = '%20'

module ResoTransport
  ODATA_TIME_FORMAT = '%Y-%m-%dT%H:%M:%SZ'.freeze

  class << self
    attr_writer :configuration
  end

  def self.configuration
    @configuration ||= Configuration.new
  end

  def self.configure
    yield(configuration)
  end

  # An OData string literal: in quotes, with any quote inside it doubled
  def self.quote(value)
    "'#{value.to_s.gsub("'", "''")}'"
  end

  # A quoted OData literal, optionally typed: 'Active', Enums.Status'Active'
  STRING_LITERAL = /(?:[A-Za-z_][\w.]*)?'(?:[^']|'')*'/

  # AND filter expressions together. One with an `or` at its top level is put
  # in parentheses first, so joining it doesn't change what it means.
  def self.and_filters(*expressions)
    parts = expressions.flatten.map { |e| e.to_s.strip }.reject(&:empty?)
    parts.map { |e| top_level_or?(e) ? "(#{e})" : e }.join(' and ')
  end

  def self.top_level_or?(expression)
    depth = 0
    expression.gsub(STRING_LITERAL) { |s| 'x' * s.length }.scan(/\(|\)|\bor\b/i) do |token|
      case token
      when '(' then depth += 1
      when ')' then depth -= 1
      else return true if depth.zero?
      end
    end
    false
  end

  def self.split_schema_and_class_name(text)
    text.to_s.partition(/(\w+)$/).first(2).map { |s| s.sub(/\.$/, '') }
  end
end
