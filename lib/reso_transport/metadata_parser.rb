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

    # The handler for each opening tag worth reading
    START_HANDLERS = {
      'Schema' => :start_schema,
      'EntitySet' => :start_entity_set,
      'EntityType' => :start_entity_type,
      'ComplexType' => :start_complex_type,
      'PropertyRef' => :start_property_ref,
      'Property' => :start_property,
      'NavigationProperty' => :start_navigation_property,
      'EnumType' => :start_enum_type,
      'Member' => :start_member,
      'Annotation' => :start_annotation
    }.freeze

    # The handler for each closing tag that finishes something
    END_HANDLERS = {
      'EntityType' => :end_entity_type,
      'ComplexType' => :end_complex_type,
      'EnumType' => :end_enum_type,
      'Member' => :end_member
    }.freeze

    def tag_start(name, args)
      handler = START_HANDLERS[name]
      send(handler, args) if handler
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
      handler = END_HANDLERS[name]
      send(handler) if handler
    end

    def datasystem?
      return @datasystem unless @datasystem.nil?

      @datasystem = @schemas.any? { |s| s.entity_types.any? { |t| t.name == 'DataSystem' } }
    end

    private

    def start_schema(args)
      @schemas << ResoTransport::Schema.from_stream(args)
    end

    def start_entity_set(args)
      @entity_sets << ResoTransport::EntitySet.from_stream(args)
    end

    def start_entity_type(args)
      @current_entity_type = ResoTransport::EntityType.from_stream(args)
    end

    def start_complex_type(args)
      @current_complex_type = ResoTransport::EntityType.from_stream(args)
    end

    def start_property_ref(args)
      @current_entity_type.primary_key = args['Name'] if @current_entity_type
    end

    def start_property(args)
      current_type&.properties&.push(ResoTransport::Property.from_stream(args.merge(schema: @schemas.last)))
    end

    def start_navigation_property(args)
      current_type&.navigation_properties&.push(ResoTransport::Property.from_stream(args))
    end

    def start_enum_type(args)
      @current_enum_type = ResoTransport::Enum.from_stream(args.merge(schema: @schemas.last))
    end

    def start_member(args)
      @current_member = ResoTransport::Member.from_stream(args)
    end

    # Only annotations on enum members are kept
    def start_annotation(args)
      @current_member.annotation = args['String'] if @current_enum_type && @current_member
    end

    def end_entity_type
      if @current_entity_type
        @current_entity_type.schema = @schemas.last.namespace
        @schemas.last.entity_types << @current_entity_type
      end
      @current_entity_type = nil
    end

    def end_complex_type
      if @current_complex_type
        @current_complex_type.schema = @schemas.last.namespace
        @schemas.last.complex_types << @current_complex_type
      end
      @current_complex_type = nil
    end

    def end_enum_type
      @enumerations << @current_enum_type if @current_enum_type
      @current_enum_type = nil
    end

    def end_member
      @current_enum_type.members << @current_member if @current_enum_type && @current_member
      @current_member = nil
    end
  end
end
