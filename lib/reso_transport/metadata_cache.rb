module ResoTransport
  class MetadataCache
    attr_reader :name

    def initialize(name)
      @name = name
    end

    def read
      return nil if !File.exist?(name) || File.empty?(name)

      File.new(name)
    end

    def write(raw)
      File.write(name, raw.force_encoding('UTF-8')) if raw.length.positive?
      File.new(name)
    end
  end
end
