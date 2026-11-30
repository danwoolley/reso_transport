require 'test_helper'
require 'stringio'

# Regression tests for bugs found once the library could be tested offline
class FixesTest < Minitest::Test
  include OfflineClient

  def parse(xml)
    ResoTransport::MetadataParser.new.parse(xml)
  end

  def test_a_complex_type_holds_only_its_own_fields
    md = offline_client.metadata
    showing = md.schemas.flat_map(&:complex_types).detect { |c| c.name == 'Showing' }
    assert_equal %w[Instructions StartTime], showing.properties.map(&:name)
  end

  def test_a_complex_type_after_an_entity_type_does_not_leak_into_it
    parser = parse(<<~XML)
      <Edmx><DataServices><Schema Namespace="ns">
        <EntityType Name="Property"><Property Name="City" Type="Edm.String"/></EntityType>
        <ComplexType Name="Showing">
          <Property Name="Instructions" Type="Edm.String"/>
          <NavigationProperty Name="Agent" Type="ns.Member"/>
        </ComplexType>
        <EntityType Name="Member"><Property Name="MemberKey" Type="Edm.String"/></EntityType>
      </Schema></DataServices></Edmx>
    XML
    schema = parser.schemas.first
    assert_equal([['City'], ['MemberKey']], schema.entity_types.map { |e| e.properties.map(&:name) })
    assert_equal ['Instructions'], schema.complex_types.first.properties.map(&:name)
    assert_equal ['Agent'], schema.complex_types.first.navigation_properties.map(&:name)
    assert_empty schema.entity_types.first.navigation_properties
  end

  def test_a_tag_that_cannot_be_read_is_logged_not_printed
    log = StringIO.new
    previous = ResoTransport.configuration.logger
    ResoTransport.configuration.logger = Logger.new(log)
    xml = <<~XML
      <Edmx><DataServices>
        <EnumType Name="Orphan"/>
        <Schema Namespace="ns"><EntityType Name="Property"><Property Name="City" Type="Edm.String"/></EntityType></Schema>
      </DataServices></Edmx>
    XML
    parser = nil
    out, err = capture_io { parser = parse(xml) }
    assert_equal ['', ''], [out, err], 'nothing is printed'
    assert_includes log.string, 'skipped metadata tag ["EnumType"'
    assert_equal ['City'], parser.schemas.first.entity_types.first.properties.map(&:name), 'the rest is still read'
  ensure
    ResoTransport.configuration.logger = previous
  end

  def test_xml_attributes_are_readable_as_written_or_in_snake_case
    key = offline_client.resources['Property'].property('ListingKey')
    assert_equal '255', key.MaxLength
    assert_equal '255', key.max_length
    assert_equal 'false', key.nullable
    assert key.respond_to?(:MaxLength)
    assert key.respond_to?(:max_length)
    refute key.respond_to?(:precision)
    assert_raises(NoMethodError) { key.precision }
  end

  def test_quotes_in_values_are_doubled
    query = offline_client.resources['Property'].query
    assert_equal "City eq 'O''Brien'", query.eq(City: "O'Brien").compile_params['$filter']
    status = offline_client.resources['Property'].property('StandardStatus')
    assert_equal "'It''s'", status.encode("It's")
    assert_equal "'12'", ResoTransport.quote(12)
  end

  def test_count_leaves_the_query_as_it_was
    client = offline_client do |stub|
      stub.get("#{API_URL}/Property") { json('@odata.count' => 9, 'value' => [{ 'ListingKey' => '1' }]) }
    end
    query = client.resources['Property'].query.eq(City: 'Brea').limit(25)
    assert_equal 9, query.count
    assert_equal({ '$top' => 25, '$filter' => "City eq 'Brea'" }, query.compile_params)
  end

  def test_nothing_is_logged_without_a_logger
    client = ResoTransport::Client.new(endpoint: API_URL, authentication: { access_token: 't' })
    refute_includes client.connection.builder.handlers, Faraday::Response::Logger
  end

  def test_the_log_never_holds_credentials
    log = StringIO.new
    client = offline_client(logger: Logger.new(log), authentication: { access_token: 'SECRET-TOKEN' }) do |stub|
      stub.get("#{API_URL}/Property") { json('value' => []) }
    end
    client.resources['Property'].query.results
    assert_includes log.string, "#{API_URL}/Property", 'requests are logged'
    refute_includes log.string, 'SECRET-TOKEN'
  end

  def test_the_token_request_log_never_holds_credentials
    log = StringIO.new
    previous = ResoTransport.configuration.logger
    ResoTransport.configuration.logger = Logger.new(log)
    auth = ResoTransport::Authentication::FetchTokenAuth.new(
      endpoint: 'https://auth.example.com/token', client_id: 'id', client_secret: 'SECRET-PASSWORD'
    )
    basic = ['id:SECRET-PASSWORD'].pack('m0')
    stubs = Faraday::Adapter::Test::Stubs.new do |stub|
      stub.post('https://auth.example.com/token') { [200, {}, '{"access_token":"abc","expires_in":3600}'] }
    end
    auth.connection.adapter :test, stubs
    auth.authenticate
    assert_includes log.string, 'Authorization: "[FILTERED]"'
    refute_includes log.string, basic
    refute_includes log.string, 'SECRET-PASSWORD'
  ensure
    ResoTransport.configuration.logger = previous
  end
end
