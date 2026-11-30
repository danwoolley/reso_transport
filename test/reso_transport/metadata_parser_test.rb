require 'test_helper'

class MetadataParserTest < Minitest::Test
  include OfflineClient

  def md
    @md ||= offline_client.metadata
  end

  def entity(name)
    md.schemas.flat_map(&:entity_types).detect { |e| e.name == name }
  end

  def property(name)
    entity('Property').properties.detect { |p| p.name == name }
  end

  def test_entity_sets
    assert_equal %w[Property Media], md.entity_sets.map(&:name)
    set = md.entity_sets.first
    assert_equal 'org.reso.metadata', set.schema
    assert_equal 'Property', set.entity_type
  end

  def test_schemas
    assert_equal %w[org.reso.metadata.enums org.reso.metadata.complex org.reso.metadata], md.schemas.map(&:namespace)
    refute md.datasystem?
  end

  def test_entity_types
    assert_equal 'ListingKey', entity('Property').primary_key
    assert_equal 'MediaKey', entity('Media').primary_key
    assert_equal 'org.reso.metadata', entity('Property').schema
    assert_equal 11, entity('Property').properties.size
    assert_equal ['Media'], entity('Property').navigation_properties.map(&:name)
  end

  def test_property_types_and_attributes
    assert_equal 'Edm.String', property('City').data_type
    assert_equal 'Edm.Decimal', property('ListPrice').data_type
    assert_equal '255', property('ListingKey').max_length, 'XML attributes are readable in snake case'
    assert_nil property('City').enum
    assert_nil property('City').multi
  end

  def test_enums
    status = property('StandardStatus')
    assert_equal 'org.reso.metadata.enums.StandardStatus', status.enum.name
    assert_equal %w[Active ActiveUnderContract Closed], status.enum.members.map(&:name)
    assert_equal 'Active Under Contract', status.enum.members[1].annotation
    assert_equal false, status.multi

    assert property('Appliances').multi, 'a collection of enums holds many values'
    assert_equal 'org.reso.metadata.enums.Appliances', property('Appliances').enum.name
    assert property('View').multi, 'so does a flags enum'
    assert property('View').enum.is_flags
  end

  def test_complex_and_navigation_types
    showing = property('Showing')
    assert_equal 'Showing', showing.complex_type.name
    assert_equal false, showing.multi

    media = entity('Property').navigation_properties.first
    assert_equal 'Media', media.entity_type.name
    assert media.multi
  end
end
