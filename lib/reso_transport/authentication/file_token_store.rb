require 'fileutils'

module ResoTransport
  module Authentication
    # Keeps a fetched access token in a file, so a new process can reuse it
    # instead of signing in again. The file holds a live credential: it is
    # created readable by its owner only, and should live somewhere private.
    #
    # Any object with the same three methods can be passed to the client as
    # `token_store:` (e.g. one backed by Redis or the Rails cache):
    #
    #   read          -> Access, or nil when there is nothing usable
    #   write(access) -> saves it
    #   clear         -> forgets it
    class FileTokenStore
      attr_reader :path

      def initialize(path)
        @path = path.to_s
      end

      def read
        return nil unless File.file?(path)

        Access.from_h(JSON.parse(File.read(path)))
      rescue JSON::ParserError, SystemCallError
        nil
      end

      def write(access)
        FileUtils.mkdir_p(File.dirname(path), mode: 0o700)
        tmp = "#{path}.tmp-#{Process.pid}"
        File.open(tmp, File::WRONLY | File::CREAT | File::TRUNC, 0o600) { |f| f.write(JSON.generate(access.to_h)) }
        File.rename(tmp, path)
        access
      ensure
        File.delete(tmp) if tmp && File.exist?(tmp)
      end

      def clear
        File.delete(path) if File.exist?(path)
      end
    end
  end
end
