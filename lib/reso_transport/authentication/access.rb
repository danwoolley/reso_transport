module ResoTransport
  module Authentication
    # Session class for TokenAuth. This stores the access token, the token type
    # (usually `Bearer`), and the expiration date of the token.
    class Access
      # A token this close to expiring counts as expired, so it can't run out
      # between the check and the server reading the request.
      EXPIRY_MARGIN = 30

      attr_accessor :access_token, :expires, :token_type

      # Rebuild an Access from #to_h (string or symbol keys); nil if it isn't one
      def self.from_h(hash)
        return nil unless hash.is_a?(Hash)

        data = hash.transform_keys(&:to_s)
        token = data['access_token']
        expires_at = data['expires_at']
        return nil unless token.is_a?(String) && !token.empty? && expires_at.is_a?(Numeric)

        new(access_token: token, token_type: data['token_type'] || 'Bearer', expires_at: expires_at)
      end

      def initialize(options = {})
        @access_token = options[:access_token]
        @expires      = options[:expires_at] ? Time.at(options[:expires_at]) : Time.now + options[:expires_in]
        @token_type   = options[:token_type]
      end

      def expired?
        Time.now > expires - EXPIRY_MARGIN
      end

      def valid?
        !!access_token && !expired?
      end

      def to_h
        { 'access_token' => access_token, 'token_type' => token_type, 'expires_at' => expires.to_i }
      end
    end
  end
end
