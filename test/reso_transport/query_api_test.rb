require 'test_helper'

# Resource#find, paging, Client#ping and default filters
class QueryApiTest < Minitest::Test
  include OfflineClient

  # -- find --

  def test_find_fetches_one_record_by_key
    seen = nil
    client = offline_client do |stub|
      stub.get("#{API_URL}/Property('abc')") do |env|
        seen = env
        json('@odata.context' => 'x', 'ListingKey' => 'abc', 'CloseDate' => '2024-03-05')
      end
    end
    record = client.resources['Property'].find('abc')
    assert_equal 'abc', record['ListingKey']
    assert_equal Date.new(2024, 3, 5), record['CloseDate'], 'parsed like query results'
    assert_equal 'application/json', seen.request_headers['Accept']
    assert_empty seen.params
  end

  def test_find_with_select_and_expand
    seen = nil
    client = offline_client do |stub|
      stub.get("#{API_URL}/Property('abc')") do |env|
        seen = env.params
        json('ListingKey' => 'abc')
      end
    end
    client.resources['Property'].find('abc', select: %w[ListingKey City], expand: :Media)
    assert_equal({ '$select' => 'ListingKey,City', '$expand' => 'Media' }, seen)
  end

  def test_find_quotes_the_key_by_its_type
    property = offline_client.resources['Property']
    assert_equal "'abc'", property.key_literal('abc')
    assert_equal "'O''Brien'", property.key_literal("O'Brien")
    property.property('ListingKey').data_type = 'Edm.Int64'
    assert_equal '123', property.key_literal(123)
    assert_equal 'ListingKey', property.primary_key
  end

  def test_find_returns_nil_when_there_is_no_such_record
    client = offline_client { |stub| stub.get("#{API_URL}/Property('nope')") { json({ 'error' => 'not found' }, 404) } }
    assert_nil client.resources['Property'].find('nope')
  end

  def test_find_raises_on_other_errors
    client = offline_client { |stub| stub.get("#{API_URL}/Property('abc')") { [500, {}, 'oops'] } }
    error = assert_raises(ResoTransport::RequestError) { client.resources['Property'].find('abc') }
    assert_equal 500, error.response[:status]

    client = offline_client { |stub| stub.get("#{API_URL}/Property('abc')") { json('error' => { 'message' => 'no' }) } }
    assert_raises(ResoTransport::ResponseError) { client.resources['Property'].find('abc') }
  end

  # -- paging --

  # A server with three pages of two records
  def paged_client(options = {})
    @page_requests = []
    offline_client(options) do |stub|
      stub.get("#{API_URL}/Property") do |env|
        @page_requests << env.url.query
        page = (env.params['page'] || 1).to_i
        body = { 'value' => [{ 'ListingKey' => "#{page}a" }, { 'ListingKey' => "#{page}b" }] }
        body['@odata.nextLink'] = "#{API_URL}/Property?page=#{page + 1}" if page < 3
        json(body)
      end
    end
  end

  def test_each_page_follows_the_next_links
    pages = []
    query = paged_client.resources['Property'].query.limit(2)
    assert_same(query, query.each_page { |records| pages << records.map { |r| r['ListingKey'] } })
    assert_equal [%w[1a 1b], %w[2a 2b], %w[3a 3b]], pages
    assert_equal ['%24top=2', 'page=2', 'page=3'], @page_requests
    assert_nil query.next_link
  end

  def test_each_page_without_a_block_fetches_only_what_is_used
    first_two = paged_client.resources['Property'].query.each_page.first(2)
    assert_equal 2, first_two.size
    assert_equal 2, @page_requests.size, 'the third page was never requested'
  end

  def test_each_record
    query = paged_client.resources['Property'].query
    assert_equal(%w[1a 1b 2a 2b 3a 3b], query.each_record.map { |r| r['ListingKey'] })
    assert_equal(%w[1a 1b 2a], paged_client.resources['Property'].query.each_record.first(3).map do |r|
      r['ListingKey']
    end)
    assert_equal 2, @page_requests.size
  end

  def test_next_page
    query = paged_client.resources['Property'].query
    assert_nil query.next_page, 'nothing fetched yet'
    query.results
    assert_equal(%w[2a 2b], query.next_page.map { |r| r['ListingKey'] })
    assert_equal(%w[3a 3b], query.next_page.map { |r| r['ListingKey'] })
    assert_nil query.next_page
  end

  def test_a_failed_page_raises
    client = offline_client do |stub|
      stub.get("#{API_URL}/Property") do |env|
        if env.params['page']
          [503, {},
           'busy']
        else
          json('value' => [{}], '@odata.nextLink' => "#{API_URL}/Property?page=2")
        end
      end
    end
    pages = 0
    assert_raises(ResoTransport::RequestError) { client.resources['Property'].query.each_page { pages += 1 } }
    assert_equal 1, pages
  end

  # -- ping --

  def test_ping
    seen = nil
    client = offline_client do |stub|
      stub.get(API_URL) do |env|
        seen = env.request_headers
        json('value' => [])
      end
    end
    assert_equal 200, client.ping.status
    assert_equal 'Bearer test-token', seen['Authorization']
    assert_equal 'application/json', seen['Accept']
  end

  def test_ping_returns_error_responses_but_raises_when_rejected_or_unreachable
    assert_equal 404, offline_client { |s| s.get(API_URL) { [404, {}, ''] } }.ping.status
    assert_raises(ResoTransport::AccessDenied) { offline_client { |s| s.get(API_URL) { [401, {}, ''] } }.ping }
    unreachable = offline_client { |s| s.get(API_URL) { raise Faraday::ConnectionFailed, 'refused' } }
    error = assert_raises(ResoTransport::NoResponse) { unreachable.ping }
    assert_equal 'No response for service root', error.message
  end

  # -- default filters --

  def filter_of(client, &block)
    query = client.resources['Property'].query
    query = query.instance_eval(&block) if block
    query.compile_params['$filter']
  end

  def test_default_filters_are_added_to_every_query
    client = offline_client(default_filters: ["StandardStatus eq 'Active'"])
    assert_equal "StandardStatus eq 'Active'", filter_of(client)
    assert_equal "City eq 'Brea' and StandardStatus eq 'Active'", filter_of(client) { eq(City: 'Brea') }
    assert_equal "ListPrice gt 5 and StandardStatus eq 'Active'",
                 filter_of(client) { set_query_params('$filter' => 'ListPrice gt 5') }, 'a raw filter too'
  end

  def test_an_or_is_parenthesized_so_the_meaning_is_kept
    client = offline_client(default_filters: ["City eq 'Brea' or City eq 'Yorba Linda'", 'ListPrice gt 5'])
    assert_equal "(City eq 'A' or City eq 'B') and (City eq 'Brea' or City eq 'Yorba Linda') and ListPrice gt 5",
                 filter_of(client) { set_query_params('$filter' => "City eq 'A' or City eq 'B'") }
    assert_equal "(City eq 'A' or City eq 'B') and x eq 1",
                 ResoTransport.and_filters("(City eq 'A' or City eq 'B')", 'x eq 1')
    assert_equal "Name eq 'this or that' and x eq 1", ResoTransport.and_filters("Name eq 'this or that'", 'x eq 1'),
                 'an "or" inside a quoted value is not an operator'
    assert_equal 'x eq 1', ResoTransport.and_filters(nil, '', ['x eq 1'])
  end

  def test_default_filters_can_depend_on_the_resource
    seen = []
    per_resource = lambda do |resource|
      seen << resource.name
      resource.name == 'Property' ? ["StandardStatus eq 'Active'"] : []
    end
    client = offline_client(default_filters: per_resource)
    assert_equal "StandardStatus eq 'Active'", filter_of(client)
    refute client.resources['Media'].query.compile_params.key?('$filter')
    assert_equal %w[Property Media], seen
  end

  def test_no_default_filters
    refute offline_client.resources['Property'].query.limit(1).compile_params.key?('$filter')
    refute offline_client(default_filters: ['', nil]).resources['Property'].query.compile_params.key?('$filter')
  end

  def test_count_and_results_carry_the_default_filters
    seen = []
    client = offline_client(default_filters: ['ListPrice gt 5']) do |stub|
      stub.get("#{API_URL}/Property") do |env|
        seen << env.params['$filter']
        json('@odata.count' => 3, 'value' => [])
      end
    end
    query = client.resources['Property'].query.eq(City: 'Brea')
    query.count
    query.results
    assert_equal ["City eq 'Brea' and ListPrice gt 5"] * 2, seen
  end

  def test_find_respects_the_default_filters
    seen = nil
    client = offline_client(default_filters: ["StandardStatus eq 'Active'"]) do |stub|
      stub.get("#{API_URL}/Property") do |env|
        seen = env.params
        json('value' => env.params['$filter'].include?("'abc'") ? [{ 'ListingKey' => 'abc' }] : [])
      end
    end
    property = client.resources['Property']
    assert_equal 'abc', property.find('abc', select: :ListingKey)['ListingKey']
    assert_equal(
      { '$filter' => "ListingKey eq 'abc' and StandardStatus eq 'Active'", '$top' => '1',
        '$select' => 'ListingKey' }, seen
    )
    assert_nil property.find('other'), 'a record the filters exclude is not found'
  end

  def test_default_filters_can_be_set_after_the_client_is_built
    client = offline_client
    client.default_filters = ['ListPrice gt 5']
    assert_equal 'ListPrice gt 5', filter_of(client)
  end
end
