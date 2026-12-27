require "json"

# PicoRuby で動く、stdio だけの MCP server。
# tool の書き方 (MCP::Tool, MCP::Tool::Response, MCP::Server.new, StdioTransport) と
# 返す JSON は mcp gem 0.10.0 と同じ。tools 以外 (prompts, resources) は空の一覧だけを返す。
module MCP
  class Refusal < StandardError
    attr_reader :code

    def initialize(code, data)
      super(data)
      @code = code
    end
  end

  class Tool
    class Response
      def initialize(content, error: false)
        @content = content
        @error = error
      end

      def to_h = { content: @content, isError: @error }
    end

    class << self
      def description(text = nil)
        text ? @description = text : @description
      end

      def input_schema(schema = nil)
        @input_schema = InputSchema.new(schema) if schema
        @input_schema ||= InputSchema.new({})
      end

      def tool_name(name = nil)
        @tool_name = name if name
        @tool_name ||= self.name.split("::").last.gsub(/([a-z\d])([A-Z])/, '\1_\2').downcase
      end

      def to_h = { name: tool_name, description: description, inputSchema: input_schema.to_h }.compact
    end
  end

  # JSON Schema のうち type, properties, items, required だけを調べる。
  # ほかの検査の keyword は、黙って通さず定義の時に ArgumentError にする。
  class InputSchema
    TYPES = {
      "string" => ->(value) { value.is_a?(String) },
      "integer" => ->(value) { value.is_a?(Integer) },
      "number" => ->(value) { value.is_a?(Numeric) },
      "boolean" => ->(value) { value == true || value == false },
      "array" => ->(value) { value.is_a?(Array) },
      "object" => ->(value) { value.is_a?(Hash) },
      "null" => ->(value) { value.nil? }
    }.freeze
    KEYWORDS = %i[type properties items required title description default].freeze

    def initialize(schema)
      @schema = JSON.parse(JSON.generate(schema), symbolize_names: true)
      @schema[:type] ||= "object"
      check(@schema)
    end

    def to_h = @schema

    def missing(arguments) = @schema[:required] ? @schema[:required] - arguments.keys.map(&:to_s) : []

    def errors(arguments) = compare(@schema, arguments, [])

    private

    def check(schema)
      unknown = schema.keys - KEYWORDS
      raise ArgumentError, "JSON Schema keywords not supported: #{unknown.join(", ")}" unless unknown.empty?
      raise ArgumentError, "JSON Schema type not supported: #{schema[:type].inspect}" unless schema[:type].nil? || TYPES.key?(schema[:type])
      schema[:properties]&.each_value { |property| check(property) }
      check(schema[:items]) if schema[:items]
    end

    def compare(schema, value, path)
      type = schema[:type]
      if type && !TYPES.fetch(type).call(value)
        return ["The property '#/#{path.join("/")}' of type #{type_of(value)} did not match the following type: #{type} in schema #{id}"]
      end
      case value
      when Hash
        (schema[:properties] || {}).flat_map { |name, property| value.key?(name) ? compare(property, value[name], path + [name]) : [] }
      when Array
        schema[:items] ? value.each_with_index.flat_map { |element, index| compare(schema[:items], element, path + [index]) } : []
      else
        []
      end
    end

    def type_of(value) = TYPES.keys.find { |type| TYPES[type].call(value) }

    # json-schema gem が名前の無い schema に付ける名前 (UUID version 5, namespace は 0)。
    def id
      @id ||= begin
        require "digest"
        bytes = Digest::SHA1.digest("\0".b * 16 + JSON.generate(@schema).b).bytes.first(16)
        bytes[6] = bytes[6] & 0x0f | 0x50
        bytes[8] = bytes[8] & 0x3f | 0x80
        hex = bytes.map { |byte| byte.to_s(16).rjust(2, "0") }.join
        [hex[0, 8], hex[8, 4], hex[12, 4], hex[16, 4], hex[20, 12]].join("-")
      end
    end
  end

  class Server
    PROTOCOL_VERSIONS = %w[2025-11-25 2025-06-18 2025-03-26 2024-11-05].freeze
    CAPABILITIES = { tools: { listChanged: true }, prompts: { listChanged: true }, resources: { listChanged: true }, logging: {} }.freeze
    LOG_LEVELS = %w[debug info notice warning error critical alert emergency].freeze
    MISSING_CAPABILITIES = {
      "resources/subscribe" => "resources.subscribe", "resources/unsubscribe" => "resources.subscribe",
      "completion/complete" => "completions", "elicitation/create" => "elicitation"
    }.freeze
    MESSAGES = {
      -32_700 => "Parse error", -32_600 => "Invalid Request", -32_601 => "Method not found",
      -32_602 => "Invalid params", -32_603 => "Internal error"
    }.freeze

    def initialize(name:, version:, tools:)
      @info = { name: name, version: version }
      @tools = tools.to_h { |tool| [tool.tool_name, tool] }
    end

    # 1行の JSON を受け、返す JSON を返す。返す物が無い時 (通知) は nil。
    def handle_json(line)
      return JSON.generate(error(nil, -32_700, "Invalid JSON")) unless line.valid_encoding?
      response = respond(JSON.parse(line, symbolize_names: true, allow_duplicate_key: true))
      response && JSON.generate(response)
    rescue JSON::ParserError
      JSON.generate(error(nil, -32_700, "Invalid JSON"))
    end

    private

    def respond(message)
      return answer(message) unless message.is_a?(Array)
      return error(nil, -32_600, "Request is an empty array") if message.empty?
      responses = message.map { |request| answer(request) }.compact
      responses.size > 1 ? responses : responses.first
    end

    def answer(request)
      invalid = invalid_request(request)
      return error(nil, -32_600, invalid) if invalid
      id, method, params = request.values_at(:id, :method, :params)
      response =
        begin
          { jsonrpc: "2.0", id: id, result: call(method, params) }
        rescue Refusal => refusal
          error(id, refusal.code, refusal.message)
        end
      response unless id.nil?
    end

    def invalid_request(request)
      return "Request must be an array or a hash" unless request.is_a?(Hash)
      return "JSON-RPC version must be 2.0" unless request[:jsonrpc] == "2.0"
      id = request[:id]
      return "Request ID must match validation pattern, or be an integer or null" unless id.nil? || id.is_a?(Integer) || id.is_a?(String) && id.match?(/\A[a-zA-Z0-9_-]+\z/)
      method = request[:method]
      'Method name must be a string and not start with "rpc."' unless method.is_a?(String) && !method.start_with?("rpc.")
    end

    def error(id, code, data) = { jsonrpc: "2.0", id: id, error: { code: code, message: MESSAGES.fetch(code), data: data } }

    def call(method, params)
      raise Refusal.new(-32_602, "Method parameters must be an array or an object or null") unless params.nil? || params.is_a?(Array) || params.is_a?(Hash)
      if (capability = MISSING_CAPABILITIES[method])
        raise Refusal.new(-32_603, "Server does not support #{capability} (required for #{method})")
      end
      case method
      when "initialize" then introduce(params)
      when "ping" then {}
      when "tools/list" then { tools: @tools.values.map(&:to_h) }
      when "tools/call" then call_tool(params)
      when "prompts/list" then { prompts: [] }
      when "prompts/get" then raise Refusal.new(-32_603, "Prompt not found #{params[:name]}")
      when "resources/list" then { resources: [] }
      when "resources/read" then { contents: [] }
      when "resources/templates/list" then { resourceTemplates: [] }
      when "logging/setLevel" then LOG_LEVELS.include?(params[:level]) ? {} : raise(Refusal.new(-32_602, "Invalid log level #{params[:level]}"))
      when "notifications/initialized", "notifications/progress" then nil
      else raise Refusal.new(-32_601, method)
      end
    rescue NoMethodError, TypeError
      raise Refusal.new(-32_603, "Internal error handling #{method} request")
    end

    def introduce(params)
      wanted = params[:protocolVersion] if params
      { protocolVersion: PROTOCOL_VERSIONS.include?(wanted) ? wanted : PROTOCOL_VERSIONS.first, capabilities: CAPABILITIES, serverInfo: @info }
    end

    def call_tool(params)
      name = params[:name]
      tool = @tools[name] or raise Refusal.new(-32_602, "Tool not found: #{name}")
      arguments = params[:arguments] || {}
      missing = tool.input_schema.missing(arguments)
      return failure("Missing required arguments: #{missing.join(", ")}") unless missing.empty?
      errors = tool.input_schema.errors(arguments)
      return failure("Invalid arguments: #{errors.join(", ")}") unless errors.empty?
      tool.call(**arguments, server_context: nil).to_h
    rescue Refusal
      raise
    rescue => error
      failure("Internal error calling tool #{name}: #{error.message}")
    end

    def failure(text) = Tool::Response.new([{ type: "text", text: text }], error: true).to_h

    module Transports
      class StdioTransport
        def initialize(server)
          @server = server
        end

        def open
          # 既定の trap のままだと、PicoRuby は gets が戻るまで signal を処理しない。
          %w[INT TERM].each { |signal| Signal.trap(signal, "SYSTEM_DEFAULT") }
          $stdin.set_encoding("UTF-8")
          $stdout.set_encoding("UTF-8")
          while (line = $stdin.gets)
            response = @server.handle_json(line)
            next unless response
            $stdout.puts(response)
            $stdout.flush
          end
        end
      end
    end
  end
end
