module ResoTransport
  module Authentication
    # This base class defines the basic interface support by all client authentication implementations.
    class AuthStrategy
      attr_reader :access

      # Optional: where a fetched token is kept between processes (see FileTokenStore)
      attr_accessor :token_store

      # @abstract Perform requests to authenticate the client with the API
      # @return [Access] The access token object
      def authenticate(*)
        raise NotImplementedError, 'Implement me!'
      end

      # Ensure that a valid access token is present or raise an exception.
      # A token from the store is used while it's valid; otherwise a new one is
      # fetched and stored.
      # @raise [ResoWebApi::Errors::AccessDenied] If authentication fails
      def ensure_valid_access!
        return access if access && access.valid?

        @access = stored_access || store_access(authenticate)
      end

      # Resets access, including the stored token (the server may have rejected it)
      def reset
        @access = nil
        with_store(&:clear)
      end

      private

      def stored_access
        stored = with_store(&:read)
        stored if stored.respond_to?(:valid?) && stored.valid?
      end

      def store_access(access)
        with_store { |store| store.write(access) }
        access
      end

      # The store is only a shortcut: if it fails, carry on without it
      def with_store
        yield token_store if token_store
      rescue StandardError
        nil
      end
    end
  end
end
