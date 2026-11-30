require 'test_helper'
require 'tmpdir'

class OfflineClientTest < Minitest::Test
  include OfflineClient

  def test_resources_come_from_the_metadata
    resources = offline_client.resources
    assert_equal %w[Property Media], resources.keys
    property = resources['Property']
    assert_equal 'Property', property.name
    assert_equal 'Property', property.url
    assert_equal 'Edm.Decimal', property.property('ListPrice').data_type
    assert_nil property.property('Nope')
    assert_equal ['Media'], property.expandable.map(&:name)
    assert_equal 11, property.properties.size
  end

  def test_the_replication_endpoint
    assert_equal 'Property/replication', offline_client(use_replication_endpoint: true).resources['Property'].url
  end

  def test_metadata_is_downloaded_once_and_cached
    Dir.mktmpdir do |dir|
      cache = File.join(dir, 'metadata.xml')
      downloads = 0
      accept = nil
      stubs = lambda do |stub|
        stub.get("#{API_URL}/$metadata") do |env|
          downloads += 1
          accept = env.request_headers['Accept']
          [200, { 'Content-Type' => 'application/xml' }, File.read(METADATA)]
        end
      end

      assert_equal %w[Property Media], offline_client(md_file: cache, &stubs).resources.keys
      assert_equal 'application/xml', accept
      assert_equal File.read(METADATA), File.read(cache)
      assert_equal %w[Property Media], offline_client(md_file: cache, &stubs).resources.keys, 'a second client'
      assert_equal 1, downloads
    end
  end

  def test_metadata_without_a_cache_file
    client = offline_client(md_file: nil) do |stub|
      stub.get("#{API_URL}/$metadata") { [200, {}, File.read(METADATA)] }
    end
    assert_equal %w[Property Media], client.resources.keys
  end

  def test_a_failed_metadata_download_raises_and_caches_nothing
    Dir.mktmpdir do |dir|
      cache = File.join(dir, 'metadata.xml')
      client = offline_client(md_file: cache) { |stub| stub.get("#{API_URL}/$metadata") { [500, {}, 'oops'] } }
      error = assert_raises(ResoTransport::RequestError) { client.resources }
      assert_equal 500, error.response[:status]
      refute File.exist?(cache)
    end
  end

  def test_no_connection_raises_no_response
    client = offline_client(md_file: nil) do |stub|
      stub.get("#{API_URL}/$metadata") { raise Faraday::ConnectionFailed, 'refused' }
    end
    assert_raises(ResoTransport::NoResponse) { client.resources }
  end

  def test_an_authentication_hash_must_be_given
    assert_raises(ArgumentError) { ResoTransport::Client.new(endpoint: API_URL, authentication: 'token') }
    assert_raises(KeyError) { ResoTransport::Client.new(authentication: { access_token: 't' }) }
  end

  def test_split_schema_and_class_name
    assert_equal ['org.reso.metadata', 'Property'],
                 ResoTransport.split_schema_and_class_name('org.reso.metadata.Property')
    assert_equal ['', 'Property'], ResoTransport.split_schema_and_class_name('Property')
  end
end
