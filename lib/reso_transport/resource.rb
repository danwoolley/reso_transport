module ResoTransport
  Resource = Struct.new(:client, :entity_set, :localizations, :local) do
    def query
      Query.new(self)
    end

    def name
      entity_set.name
    end

    def property(name)
      entity_type&.property_map&.[](name)
    end

    def properties
      entity_type.properties
    end

    def expandable
      entity_type.navigation_properties
    end

    def entity_type
      @entity_type ||= schema.entity_types.detect { |et| et.name == entity_set.entity_type }
    end

    def schema
      @schema ||= md.schemas.detect { |s| s.namespace == entity_set.schema }
    end

    def md
      client.metadata
    end

    def parse(results)
      results.map { |r| entity_type.parse(r) }
    end

    def primary_key
      entity_type&.primary_key
    end

    # One record by its key, parsed like query results, or nil when there is
    # none. Options: select: and expand:, each a name or a list of names.
    #
    # With default filters on the client, the record must match them too: a
    # lookup by key can't carry a filter, so it is fetched with a query.
    def find(key, select: nil, expand: nil)
      return find_with_filters(key, select, expand) if client.default_filters_for(self).any? && primary_key

      response = get_by_key(key, key_params(select, expand))
      return nil if response.status == 404

      entity_type.parse(parse_record(response))
    rescue Faraday::ConnectionFailed
      raise NoResponse.new(request, nil, self)
    end

    # The key as an OData literal: quoted unless the key field is a number
    def key_literal(key)
      type = property(primary_key.to_s)&.data_type
      type.nil? || type == 'Edm.String' ? ResoTransport.quote(key) : key.to_s
    end

    def get_by_key(key, params = {})
      client.connection.get("#{url}(#{key_literal(key)})", params) do |req|
        req.headers['Accept'] = 'application/json'
        @request = req
      end
    end

    def get(params)
      client.connection.get(url, params) do |req|
        req.headers['Accept'] = 'application/json'
        @request = req
      end
    end

    def get_next_link_results(next_link)
      client.connection.get(next_link) do |req|
        req.headers['Accept'] = 'application/json'
        @request = req
      end
    end

    def url
      return local['ResourcePath'].gsub(%r{^/}, '') if local

      raise LocalizationRequired, self if localizations.any? && local.nil?

      return "#{name}/replication" if client.use_replication_endpoint

      name
    end

    def localization(name)
      self.local = localizations[name] if localizations.key?(name)
      self
    end

    def to_s
      %(#<ResoTransport::Resource entity_set="#{name}", schema="#{schema&.namespace}">)
    end

    def inspect
      to_s
    end

    def request
      return @request.to_h if @request.respond_to? :to_h

      {}
    end

    private

    def key_params(select, expand)
      params = {}
      params['$select'] = Array(select).join(',') if select
      params['$expand'] = Array(expand).join(',') if expand
      params
    end

    def parse_record(response)
      raise RequestError.new(request, response, self) unless response.success?

      record = JSON.parse(response.body)
      raise ResponseError.new(request, response, self) if record.key?('error')

      record
    end

    def find_with_filters(key, select, expand)
      q = query.set_query_params('$filter' => "#{primary_key} eq #{key_literal(key)}").limit(1)
      q = q.select(*Array(select)) if select
      q = q.expand(*Array(expand)) if expand
      q.results.first
    end
  end
end
