require 'test_helper'

class PropertyTest < Minitest::Test
  include OfflineClient

  def property(name)
    @resource ||= offline_client.resources['Property']
    @resource.property(name)
  end

  def test_parse_plain_values
    assert_equal 'Brea', property('City').parse('Brea')
    assert_equal 500_000, property('ListPrice').parse(500_000)
  end

  def test_parse_dates
    stamp = property('ModificationTimestamp').parse('2024-03-05T10:20:30Z')
    assert_kind_of DateTime, stamp
    assert_equal [2024, 3, 5, 10, 20, 30], [stamp.year, stamp.month, stamp.day, stamp.hour, stamp.minute, stamp.second]
    assert_equal Date.new(2024, 3, 5), property('CloseDate').parse('2024-03-05')
    assert_nil property('CloseDate').parse('not a date')
  end

  def test_parse_enums
    assert_equal 'Active Under Contract', property('StandardStatus').parse('ActiveUnderContract'), 'the display name'
    assert_equal 'Active', property('StandardStatus').parse('Active'), 'no display name: the member name'
    assert_equal 'Withdrawn', property('StandardStatus').parse('Withdrawn'), 'an unknown value is left alone'
  end

  def test_parse_multiple_values
    assert_equal ['Dishwasher', 'Gas Range'], property('Appliances').parse(%w[Dishwasher GasRange]), 'a JSON array'
    assert_equal ['Dishwasher', 'Gas Range'], property('Appliances').parse('Dishwasher, GasRange'), 'a comma list'
    assert_equal ['Ocean', 'City Lights'], property('View').parse('Ocean,CityLights'), 'a flags enum'
  end

  def test_parse_complex_and_expanded_values
    showing = property('Showing').parse({ 'Instructions' => 'Call first', 'StartTime' => '2024-03-05T10:00:00Z' })
    assert_equal 'Call first', showing['Instructions']
    assert_kind_of DateTime, showing['StartTime']

    type = offline_client.resources['Property'].entity_type
    record = type.parse({ 'City' => 'Brea', 'CloseDate' => '2024-03-05', 'Unknown' => 'kept', 'ListPrice' => nil,
                          'Media' => [{ 'MediaKey' => 'm1', 'MediaModificationTimestamp' => '2024-03-05T10:00:00Z' }] })
    assert_equal Date.new(2024, 3, 5), record['CloseDate']
    assert_equal 'kept', record['Unknown'], 'fields missing from the metadata pass through'
    assert_nil record['ListPrice']
    assert_kind_of DateTime, record['Media'].first['MediaModificationTimestamp'], 'expanded records are parsed too'
  end

  def test_encode
    assert_equal "'Brea'", property('City').encode('Brea')
    assert_equal 500_000, property('ListPrice').encode(500_000)
    assert_equal 3, property('BedroomsTotal').encode(3)
    assert_equal '2024-03-05T10:20:30Z', property('ModificationTimestamp').encode(Time.utc(2024, 3, 5, 10, 20, 30))
    assert_equal '2024-03-05T10:20:30Z', property('ModificationTimestamp').encode('2024-03-05 10:20:30 UTC')
  end

  def test_encode_enums
    assert_equal "'ActiveUnderContract'", property('StandardStatus').encode('Active Under Contract'),
                 'from the display name'
    assert_equal "'ActiveUnderContract'", property('StandardStatus').encode('ActiveUnderContract'), 'or the member name'
    assert_equal "'Active'", property('StandardStatus').encode('Active')
  end
end
