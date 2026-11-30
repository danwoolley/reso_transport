module ResoTransport
  class Client
    # Keeps the connection to the server open between requests, so only the
    # first request pays for the TCP and TLS handshakes.
    DEFAULT_ADAPTER = :net_http_persistent

    # Seconds to wait for a connection to open, and for the server to send
    # more of a response once it has started.
    DEFAULT_OPEN_TIMEOUT = 10
    DEFAULT_TIMEOUT      = 60

    # Filters ANDed into every query: an array of OData expressions, or
    # something that responds to `call(resource)` and returns one
    attr_accessor :default_filters

    attr_reader :connection, :uid, :vendor, :endpoint, :authentication, :md_file, :md_cache, :ds_file, :ds_cache,
                :use_replication_endpoint

    def initialize(options)
      @use_replication_endpoint = options.fetch(:use_replication_endpoint, false)
      @endpoint                 = options.fetch(:endpoint)
      @authentication           = ensure_valid_auth_strategy(options.fetch(:authentication))
      @vendor                   = options.fetch(:vendor, {})
      @faraday_options          = options.fetch(:faraday_options, {})
      @logger                   = options.fetch(:logger, nil)
      @adapter                  = Array(options.fetch(:adapter, DEFAULT_ADAPTER))
      @default_filters          = options.fetch(:default_filters, nil)
      @retry_options            = Retry.options_for(options.fetch(:retries, nil))
      assign_metadata_options(options)
      assign_request_options(options)
      use_token_store(options.fetch(:token_store, nil))
      @connection = establish_connection(@endpoint)
    end

    def establish_connection(url)
      Faraday.new(url, connection_options) do |faraday|
        faraday.request :url_encoded
        Client.log_to(faraday, @logger || ResoTransport.configuration.logger)
        # Outside the authentication, so a retried request is signed afresh
        faraday.use Retry, @retry_options
        faraday.use Authentication::Middleware, @authentication
        faraday.adapter(*@adapter)
      end
    end

    # Log requests and responses when there's a logger to log to. Credentials
    # in the Authorization header are never written to it.
    def self.log_to(faraday, logger)
      return unless logger

      faraday.response :logger, logger do |log|
        log.filter(/(Authorization: )"[^"]*"/i, '\1"[FILTERED]"')
      end
    end

    def resources
      @resources ||= metadata.entity_sets.map { |es| { es.name => resource_for(es) } }.reduce(:merge!)
    end

    def resource_for(entity_set)
      localizations = {}
      localizations = datasystem.localizations_for(entity_set.entity_type) if metadata.datasystem?

      Resource.new(self, entity_set, localizations)
    end

    def metadata
      @metadata ||= Metadata.new(self)
    end

    def datasystem
      @datasystem ||= Datasystem.new(self)
    end

    # The default filters that apply to a resource's queries
    def default_filters_for(resource)
      filters = default_filters.respond_to?(:call) ? default_filters.call(resource) : default_filters
      Array(filters).map { |f| f.to_s.strip }.reject(&:empty?)
    end

    # One authenticated request to the service root, to check the server is
    # there and accepts our credentials. Returns the response whatever its
    # status, except that a rejected token raises AccessDenied and no
    # connection raises NoResponse.
    def ping
      request = nil
      connection.get('') do |req|
        req.headers['Accept'] = 'application/json'
        request = req
      end
    rescue Faraday::ConnectionFailed
      raise NoResponse.new(request.respond_to?(:to_h) ? request.to_h : {}, nil, 'service root')
    end

    def fetch(url, headers = {})
      connection.get(url) do |req|
        req.headers.merge!(headers)
      end
    end

    def to_s
      %(#<ResoTransport::Client endpoint="#{endpoint}", md_file="#{md_file}", ds_file="#{ds_file}">)
    end

    def inspect
      to_s
    end

    private

    def assign_metadata_options(options)
      @md_file  = options.fetch(:md_file, nil)
      @ds_file  = options.fetch(:ds_file, nil)
      @md_cache = options.fetch(:md_cache, ResoTransport::MetadataCache)
      @ds_cache = options.fetch(:ds_cache, ResoTransport::MetadataCache)
    end

    # Timeouts for API requests, shared with the authentication's token requests
    def assign_request_options(options)
      @request_options = {
        open_timeout: options.fetch(:open_timeout, DEFAULT_OPEN_TIMEOUT),
        timeout: options.fetch(:timeout, DEFAULT_TIMEOUT)
      }.compact
      @authentication.request_options = @request_options if @authentication.respond_to?(:request_options=)
    end

    # The timeouts are defaults: anything in faraday_options[:request] wins
    def connection_options
      request = @request_options.merge((@faraday_options[:request] || {}).to_h)
      @faraday_options.merge(request: request)
    end

    # A fetched token can be kept between processes: pass `token_store:` a file
    # path, or any object with read / write(access) / clear. Static tokens
    # have nothing to fetch, so they ignore it.
    def use_token_store(store)
      return if store.nil? || !@authentication.is_a?(Authentication::FetchTokenAuth)

      store = Authentication::FileTokenStore.new(store) if store.is_a?(String) || store.is_a?(Pathname)
      @authentication.token_store = store
    end

    def ensure_valid_auth_strategy(options)
      case options
      when Hash
        if options.key?(:endpoint)
          Authentication::FetchTokenAuth.new(options)
        else
          Authentication::StaticTokenAuth.new(options)
        end
      else
        raise ArgumentError, "#{options.inspect} invalid:  cannot determine strategy"
      end
    end
  end
end
