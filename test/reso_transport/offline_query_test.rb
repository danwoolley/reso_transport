require 'test_helper'

# Query building and result handling, against the fixture metadata and a stubbed server
class OfflineQueryTest < Minitest::Test
  include OfflineClient

  def query(client = offline_client)
    client.resources['Property'].query
  end

  def test_paging_and_shaping_options
    assert_equal({ '$top' => 1 }, query.limit(1).compile_params)
    assert_equal({ '$top' => 1, '$skip' => 10 }, query.limit(1).offset(10).compile_params)
    assert_equal({ '$top' => 1, '$count' => true }, query.limit(1).include_count.compile_params)
    assert_equal({ '$orderby' => 'ListPrice' }, query.order(:ListPrice).compile_params)
    assert_equal({ '$orderby' => 'ListPrice desc' }, query.order(:ListPrice, :desc).compile_params)
    assert_equal({ '$top' => 1, replication: true },
                 query.limit(1).set_query_params({ replication: true }).compile_params)
  end

  def test_select_and_expand_accumulate
    expected = { '$select' => 'City,ListPrice' }
    assert_equal expected, query.select(:City).select(:ListPrice).compile_params
    assert_equal expected, query.select('City', 'ListPrice').compile_params
    assert_equal expected, query.select(%w[City ListPrice]).compile_params
    assert_equal expected, query.select(:City, :ListPrice, :City).compile_params, 'no duplicates'
    assert_equal({ '$expand' => 'Media,Rooms' }, query.expand(:Media).expand('Rooms').compile_params)
  end

  def filter(&)
    query.instance_eval(&).compile_params['$filter']
  end

  def test_filters
    assert_equal("City eq 'Brea'", filter { eq(City: 'Brea') })
    assert_equal("City ne 'Brea'", filter { ne(City: 'Brea') })
    assert_equal("City eq 'Brea' and ListPrice eq 100", filter { eq(City: 'Brea').eq(ListPrice: 100) })
    assert_equal('ListPrice gt 1 and ListPrice ge 2 and ListPrice lt 3 and ListPrice le 4',
                 filter { gt(ListPrice: 1).ge(ListPrice: 2).lt(ListPrice: 3).le(ListPrice: 4) })
    assert_equal("StandardStatus eq 'ActiveUnderContract'", filter { eq(StandardStatus: 'Active Under Contract') })
    assert_equal('ModificationTimestamp gt 2024-03-05T10:20:30Z',
                 filter { gt(ModificationTimestamp: Time.utc(2024, 3, 5, 10, 20, 30)) })
  end

  def test_filter_groups
    assert_equal("(City eq 'Brea' and ListPrice ge 100 and ListPrice le 200)",
                 filter { all { eq(City: 'Brea').ge(ListPrice: 100).le(ListPrice: 200) } })
    assert_equal("(City eq 'Brea' or ListPrice ge 100)", filter { any { eq(City: 'Brea').ge(ListPrice: 100) } })
    assert_equal("(City eq 'Brea' or City eq 'Yorba Linda') and (StandardStatus eq 'Active' and ListPrice le 200)",
                 filter do
                   any do
                     eq(City: 'Brea').eq(City: 'Yorba Linda')
                   end.all { eq(StandardStatus: 'Active').le(ListPrice: 200) }
                 end)
    cities = ['Brea', 'Yorba Linda']
    assert_equal("ListPrice eq 1000 and (City eq 'Brea' or City eq 'Yorba Linda')",
                 filter { eq(ListPrice: 1000).any { cities.each { |c| eq(City: c) } } })
  end

  def test_an_unknown_field_is_an_error
    error = assert_raises(ResoTransport::EncodeError) { query.eq(Nope: 1) }
    assert_equal 'Property Nope not found for Property', error.message
  end

  def test_results_are_fetched_and_parsed
    seen = nil
    client = offline_client do |stub|
      stub.get("#{API_URL}/Property") do |env|
        seen = env
        first = { 'ListingKey' => '1', 'CloseDate' => '2024-03-05', 'StandardStatus' => 'ActiveUnderContract' }
        second = { 'ListingKey' => '2', 'CloseDate' => nil, 'StandardStatus' => 'Closed' }
        json('@odata.nextLink' => "#{API_URL}/Property?$skip=2", 'value' => [first, second])
      end
    end
    q = query(client).eq(City: 'Yorba Linda').limit(2)
    results = q.results

    assert_equal(%w[1 2], results.map { |r| r['ListingKey'] })
    assert_equal Date.new(2024, 3, 5), results.first['CloseDate']
    assert_equal 'Active Under Contract', results.first['StandardStatus']
    assert_equal "#{API_URL}/Property?$skip=2", q.next_link
    assert_equal({ '$filter' => "City eq 'Yorba Linda'", '$top' => '2' }, seen.params)
    assert_includes seen.url.to_s, 'Yorba%20Linda', 'spaces are sent as %20, which some servers require'
    assert_equal 'application/json', seen.request_headers['Accept']
    assert_equal 'Bearer test-token', seen.request_headers['Authorization']
  end

  def test_no_value_means_no_results
    client = offline_client { |stub| stub.get("#{API_URL}/Property") { json({}) } }
    q = query(client)
    assert_equal [], q.results
    assert_nil q.next_link
  end

  def test_count
    seen = nil
    client = offline_client do |stub|
      stub.get("#{API_URL}/Property") do |env|
        seen = env.params
        json('@odata.count' => 1234, 'value' => [{ 'ListingKey' => '1' }])
      end
    end
    assert_equal 1234, query(client).eq(City: 'Brea').count
    assert_equal({ '$filter' => "City eq 'Brea'", '$top' => '1', '$count' => 'true' }, seen)
  end

  def test_count_is_zero_when_the_server_sends_none
    client = offline_client { |stub| stub.get("#{API_URL}/Property") { json('value' => []) } }
    assert_equal 0, query(client).count
  end

  def test_an_http_error_raises_request_error
    client = offline_client { |stub| stub.get("#{API_URL}/Property") { json({ 'error' => 'bad filter' }, 400) } }
    error = assert_raises(ResoTransport::RequestError) { query(client).results }
    assert_equal 'Received 400 for Property', error.message
    assert_equal 400, error.response[:status]
    assert_includes error.response[:body], 'bad filter'
  end

  def test_an_error_in_a_successful_response_raises_response_error
    client = offline_client { |stub| stub.get("#{API_URL}/Property") { json('error' => { 'message' => 'nope' }) } }
    assert_raises(ResoTransport::ResponseError) { query(client).results }
  end

  def test_unauthorized_raises_access_denied
    client = offline_client { |stub| stub.get("#{API_URL}/Property") { [401, {}, ''] } }
    assert_raises(ResoTransport::AccessDenied) { query(client).results }
  end

  def test_replication_follows_the_next_link
    urls = []
    client = offline_client(use_replication_endpoint: true) do |stub|
      stub.get("#{API_URL}/Property/replication") do |env|
        urls << env.url.to_s
        json('@odata.nextLink' => "#{API_URL}/Property/replication?next=abc", 'value' => [{ 'ListingKey' => '1' }])
      end
    end
    q = query(client).set_query_params(replication: true)
    q.results
    q.results
    assert_equal ["#{API_URL}/Property/replication?replication=true", "#{API_URL}/Property/replication?next=abc"], urls
  end
end
