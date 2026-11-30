module ResoTransport
  Query = Struct.new(:resource) do
    def all(*_contexts, &block)
      new_query_context('and')
      instance_eval(&block)
      clear_query_context
      self
    end

    def any(&block)
      new_query_context('or')
      instance_eval(&block)
      clear_query_context
      self
    end

    %i[eq ne gt ge lt le].each do |op|
      define_method(op) do |conditions|
        conditions.each_pair do |k, v|
          current_query_context << "#{k} #{op} #{encode_value(k, v)}"
        end
        self
      end
    end

    # Public API since the first release, so it keeps its name
    def set_query_params(params) # rubocop:disable Naming/AccessorMethodName
      query_parameters.merge!(params)
      self
    end

    def limit(size)
      options[:top] = size
      self
    end

    def offset(size)
      options[:skip] = size
      self
    end

    def order(field, dir = nil)
      options[:orderby] = [field, dir].join(' ').strip
      self
    end

    def include_count
      options[:count] = true
      self
    end

    def page(token)
      options[:next] = token
      self
    end

    def select(*fields)
      os = options.fetch(:select, '').split(',')
      options[:select] = (os + Array(fields)).uniq.join(',')

      self
    end

    def expand(*names)
      ex = options.fetch(:expand, '').split(',')
      options[:expand] = (ex + Array(names)).uniq.join(',')

      self
    end

    # How many records match. Asks for one record and the total, without
    # changing this query, so it can still be used to fetch results.
    def count
      parsed = handle_response response(compile_params.merge('$top' => 1, '$count' => true))
      parsed.fetch('@odata.count', 0)
    end

    def results
      parsed = handle_response response
      @next_link = parsed.fetch('@odata.nextLink', nil)
      results = Array(parsed.delete('value'))
      resource.parse(results)
    end

    # The page after the last one fetched, or nil when there isn't one
    def next_page
      return nil if next_link.nil?

      parsed = handle_response resource.get_next_link_results(next_link)
      @next_link = parsed.fetch('@odata.nextLink', nil)
      resource.parse(Array(parsed.delete('value')))
    rescue Faraday::ConnectionFailed
      raise NoResponse.new(resource.request, nil, resource)
    end

    # Yields each page of results in turn, following the server's next links
    # until they run out. Without a block, returns an Enumerator.
    #
    #   query.each_page { |records| save(records) }
    #   query.each_page.first(3)            # at most three pages
    #   query.each_record.first(500)        # stops fetching once it has 500
    def each_page
      return enum_for(:each_page) unless block_given?

      page = results
      loop do
        yield page
        page = next_page
        break if page.nil?
      end
      self
    end

    # Yields every record, fetching pages as they're needed
    def each_record(&block)
      return enum_for(:each_record) unless block_given?

      each_page { |page| page.each(&block) }
    end

    # Can only be accessed after results call or if it's being set
    def next_link
      @next_link
    end

    # used for setting the next_link with trestle's replication strategy
    def next_link=(link)
      @next_link = link
    end

    def response(params = compile_params)
      use_next_link? ? resource.get_next_link_results(next_link) : resource.get(params)
    rescue Faraday::ConnectionFailed
      raise NoResponse.new(resource.request, nil, resource)
    end

    def use_next_link?
      compile_params[:replication] && !next_link.nil?
    end

    def handle_response(response)
      raise RequestError.new(resource.request, response, resource) unless response.success?

      parsed = JSON.parse(response.body)
      raise ResponseError.new(resource.request, response, resource) if parsed.key?('error')

      parsed
    end

    def new_query_context(context)
      @last_query_context ||= 0
      @current_query_context = @last_query_context + 1
      sub_queries[@current_query_context][:context] = context
    end

    def clear_query_context
      @last_query_context = @current_query_context
      @current_query_context = nil
    end

    def current_query_context
      @current_query_context ||= nil
      sub_queries[@current_query_context || :global][:criteria]
    end

    def options
      @options ||= {}
    end

    def query_parameters
      @query_parameters ||= {}
    end

    def sub_queries
      @sub_queries ||= Hash.new { |h, k| h[k] = { context: 'and', criteria: [] } }
    end

    def compile_filters
      groups = sub_queries.dup
      global = groups.delete(:global)
      filter_groups = groups.values

      filter_chunks = []

      filter_chunks << global[:criteria].join(" #{global[:context]} ") if global && global[:criteria]&.any?

      filter_chunks << filter_groups.map do |g|
        "(#{g[:criteria].join(" #{g[:context]} ")})"
      end.join(' and ')

      filter_chunks.reject { |c| c == '' }.join(' and ')
    end

    def compile_params
      params = {}

      options.each_pair do |k, v|
        params["$#{k}"] = v
      end

      params['$filter'] = compile_filters unless sub_queries.empty?
      params.merge!(query_parameters) unless query_parameters.empty?

      defaults = resource.client.default_filters_for(resource)
      params['$filter'] = ResoTransport.and_filters(params['$filter'], defaults) if defaults.any?

      params
    end

    def encode_value(key, val)
      field = resource.property(key.to_s)
      raise EncodeError.new(resource, key) if field.nil?

      field.encode(val)
    end
  end
end
