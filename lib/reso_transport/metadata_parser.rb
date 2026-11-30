module ResoTransport
  class MetadataParser
    include REXML::StreamListener

    attr_reader :schemas, :entity_sets, :enumerations

    def initialize
      @schemas = []
      @entity_sets = []
      @entity_types = []
      @enumerations = []

      @current_entity_type = nil
      @current_complex_type = nil
      @current_enum_type = nil
      @current_member = nil

      @datasystem = nil
    end

    def parse(doc)
      REXML::Document.parse_stream(doc, self)
      finalize
      self
    end

    def finalize
      schemas.each do |s|
        s.entity_types.each do |et|
          et.properties.each do |p|
            p.finalize_type(self)
          end

          et.navigation_properties.each do |p|
            p.finalize_type(self)
          end
        end

        s.complex_types.each do |et|
          et.properties.each do |p|
            p.finalize_type(self)
          end
        end
      end
    end

    # Schema ->
    #   EnumType ->
    #     Members ->
    #       Annotation
    #   EntityType ->
    #     Key
    #     Properties ->
    #       enumerations
    #

    def tag_start(name, args)
      case name
      when 'Schema'
        @schemas << ResoTransport::Schema.from_stream(args)
      when 'EntitySet'
        @entity_sets << ResoTransport::EntitySet.from_stream(args)
      when 'EntityType'
        @current_entity_type = ResoTransport::EntityType.from_stream(args)
      when 'ComplexType'
        @current_complex_type = ResoTransport::EntityType.from_stream(args)
      when 'PropertyRef'
        @current_entity_type.primary_key = args['Name'] if @current_entity_type
      when 'Property'
        current_type&.properties&.push(ResoTransport::Property.from_stream(args.merge(schema: @schemas.last)))
      when 'NavigationProperty'
        current_type&.navigation_properties&.push(ResoTransport::Property.from_stream(args))
      when 'EnumType'
        @current_enum_type = ResoTransport::Enum.from_stream(args.merge(schema: @schemas.last))
      when 'Member'
        @current_member = ResoTransport::Member.from_stream(args)
      when 'Annotation'
        if @current_enum_type && @current_member
          @current_member.annotation = args['String']
        elsif @current_entity_type || @current_complex_type
          # raise args.inspect
        end
      end
    rescue StandardError => e
      # One tag we can't read shouldn't lose the rest of the metadata. Say so in
      # the log, never on stdout, which belongs to the program using this gem.
      tag = [name, args].inspect
      ResoTransport.configuration.logger&.warn("ResoTransport: skipped metadata tag #{tag}: #{e.inspect}")
    end

    # The EntityType or ComplexType being read, if any
    def current_type
      @current_entity_type || @current_complex_type
    end

    def enumeration(name)
      @enumerations_by_name ||= enumerations.to_h { |e| [e.name, e] }
      @enumerations_by_name[name]
    end

    def tag_end(name)
      case name
      when 'EntityType'
        if @current_entity_type
          @current_entity_type.schema = @schemas.last.namespace
          @schemas.last.entity_types << @current_entity_type
        end
        @current_entity_type = nil
      when 'ComplexType'
        if @current_complex_type
          @current_complex_type.schema = @schemas.last.namespace
          @schemas.last.complex_types << @current_complex_type
        end
        @current_complex_type = nil
      when 'EnumType'
        @enumerations << @current_enum_type if @current_enum_type
        @current_enum_type = nil
      when 'Member'
        @current_enum_type.members << @current_member if @current_enum_type && @current_member
        @current_member = nil
      end
    end

    def datasystem?
      return @datasystem unless @datasystem.nil?

      @datasystem = @schemas.any? { |s| s.entity_types.any? { |t| t.name == 'DataSystem' } }
    end
  end
end
