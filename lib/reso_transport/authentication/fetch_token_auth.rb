module ResoTransport
  module Authentication
    class FetchTokenAuth < AuthStrategy
      SECRET_PARAMS = %i[client_secret password].freeze

      attr_reader :endpoint, :client_id, :client_secret, :grant_type, :scope, :username, :password

      # Faraday request options (timeouts) for the token request; the client sets them
      attr_accessor :request_options

      def initialize(options)
        super()

        @grant_type    = options.fetch(:grant_type, 'client_credentials')
        @scope         = options.fetch(:scope, 'api')
        @client_id     = options.fetch(:client_id)
        @client_secret = options.fetch(:client_secret)
        @endpoint      = options.fetch(:endpoint)
        @username      = options.fetch(:username, nil)
        @password      = options.fetch(:password, nil)
        @request       = nil
      end

      def connection
        @connection ||= Faraday.new(@endpoint, request: request_options || {}) do |faraday|
          faraday.request :url_encoded
          faraday.request :authorization, :basic, client_id, client_secret
          Client.log_to(faraday, ResoTransport.configuration.logger)
          faraday.adapter Faraday.default_adapter
        end
      end

      def authenticate
        response = connection.post(nil, auth_params) { |req| @request = req }
        json = parse_token_response(response.body)

        # Some token servers (e.g. AWS Cognito behind a proxy) report failures
        # with HTTP 200 and an OAuth error body, so check the body too.
        if token_failed?(response, json)
          raise AccessDenied.new(request, response, 'token', reason: token_error_reason(response, json))
        end

        access_from(json)
      end

      # The last token request, for errors. The credentials in its body are
      # filtered out, since errors often end up in logs.
      def request
        return {} unless @request.respond_to? :to_h

        details = @request.to_h
        details[:body] = filter_secrets(details[:body]) if details[:body].is_a?(Hash)
        details
      end

      private

      def filter_secrets(body)
        body.to_h { |k, v| [k, SECRET_PARAMS.include?(k.to_sym) && v ? '[FILTERED]' : v] }
      end

      def token_failed?(response, json)
        !response.success? || json['error'] || !json['access_token']
      end

      def access_from(json)
        Access.new({
          access_token: json.fetch('access_token'),
          expires_in: json.fetch('expires_in', 1 << (((1.size * 8) - 2) - 1)),
          token_type: json.fetch('token_type', 'Bearer')
        })
      end

      def parse_token_response(body)
        json = JSON.parse(body.to_s)
        json.is_a?(Hash) ? json : {}
      rescue JSON::ParserError
        {}
      end

      # Prefer the OAuth error fields (RFC 6749 section 5.2) over the HTTP reason phrase
      def token_error_reason(response, json)
        reason = [json['error'], json['error_description']].compact.map(&:to_s).reject(&:empty?).join(': ')
        reason = "no access_token in token response (HTTP #{response.status})" if reason.empty? && response.success?
        reason.empty? ? response.reason_phrase : reason
      end

      def auth_params
        params = {
          client_id: client_id,
          client_secret: client_secret,
          grant_type: grant_type,
          scope: scope
        }

        if grant_type == 'password'
          params[:username] = username
          params[:password] = password
        end

        params
      end
    end
  end
end
