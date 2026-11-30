module ResoTransport
  Property = Struct.new(:name, :data_type, :attrs, :multi, :enum, :complex_type, :entity_type) do
    def self.from_stream(args)
      new(args['Name'], args['Type'], args)
    end

    def parse(value)
      case value
      when Array
        value.map { |v| parser_object.parse_value(v) }
      else
        if multi
          value.split(',').map(&:strip).map { |v| parser_object.parse_value(v) }
        else
          parser_object.parse_value(value)
        end
      end
    end

    def parse_value(value)
      case data_type
      when 'Edm.DateTimeOffset' then parse_or_nil(DateTime, value)
      when 'Edm.Date' then parse_or_nil(Date, value)
      else value
      end
    end

    def encode(value)
      case value
      when Array
        value.map { |v| parser_object.encode_value(v) }
      else
        parser_object.encode_value(value)
      end
    end

    def encode_value(value)
      case data_type
      when 'Edm.String'
        ResoTransport.quote(value)
      when 'Edm.DateTimeOffset'
        if value.respond_to?(:to_datetime)
          value.to_datetime.strftime(ODATA_TIME_FORMAT)
        else
          DateTime.parse(value).strftime(ODATA_TIME_FORMAT)
        end
      else
        value
      end
    end

    def parser_object
      enum || complex_type || entity_type || self
    end

    def finalize_type(parser)
      type_name, is_collection = split_type_name
      finalize_enum(parser, type_name, is_collection)

      schema_name, collection_name = ResoTransport.split_schema_and_class_name(type_name)
      return unless (schema = parser.schemas.detect { |e| e.namespace == schema_name })

      finalize_schema_types(schema, collection_name, is_collection)
    end

    # The XML attributes of the property are readable as methods, as written
    # (`MaxLength`) or in snake case (`max_length`)
    def method_missing(name, *args, &)
      key = attr_key(name)
      key ? attrs[key] : super
    end

    def respond_to_missing?(name, include_private = false)
      !attr_key(name).nil? || super
    end

    private

    def parse_or_nil(klass, value)
      klass.parse(value)
    rescue StandardError
      nil
    end

    # The type name without Collection(...) or Edm., and whether it was a collection
    def split_type_name
      case data_type
      when /^Collection\((.*)\)$/ then [::Regexp.last_match(1), true]
      when /^Edm\.(.*)$/ then [::Regexp.last_match(1), false]
      else [data_type, false]
      end
    end

    def finalize_enum(parser, type_name, is_collection)
      return unless (enum = parser.enumeration(type_name))

      self.multi = is_collection || enum.is_flags
      self.enum = enum
    end

    def finalize_schema_types(schema, collection_name, is_collection)
      if (complex_type = schema.complex_types.detect { |c| c.name == collection_name })
        self.multi = is_collection
        self.complex_type = complex_type
      end

      return unless (entity_type = schema.entity_types.detect { |et| et.name == collection_name })

      self.multi = is_collection
      self.entity_type = entity_type
    end

    def attr_key(name)
      return nil unless attrs.is_a?(Hash)

      [name.to_s, camelize(name)].find { |key| attrs.key?(key) }
    end

    def camelize(name)
      name.to_s.split('_').map(&:capitalize).join
    end
  end
end
