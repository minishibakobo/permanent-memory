Encoding.default_external = Encoding::UTF_8
require "test/unit"
require_relative "support/cases"
require_relative "support/conversation"
require_relative "support/fake_esa"

class ServerTest < Test::Unit::TestCase
  ROOT = File.expand_path("..", __dir__)
  RUBY = File.join(ROOT, ".picoruby/bin/ruby")
  COMMAND = [RUBY, File.join(ROOT, "scripts/mcp_server.rb")].freeze
  GOLDEN = JSON.parse(File.read(File.join(__dir__, "golden.json"))).freeze

  def setup
    @esa = FakeEsa.new
  end

  def teardown
    @esa.close
  end

  def converse(lines, replies = [], esa: @esa, **options)
    esa.script(replies)
    Conversation.run(options.delete(:command) || COMMAND, lines, esa, **options)
  end

  def texts(result) = result["output"].map { JSON.parse(it) }

  Cases.all.each do |name, (lines, replies)|
    test "CRuby版と同じ: #{name}" do
      assert_equal(GOLDEN.fetch(name), converse(lines, replies || []))
    end
  end

  test "記録と組の名前がそろっている" do
    assert_equal(GOLDEN.keys, Cases.all.keys)
  end

  test "serverはPicoRubyで動く" do
    output, status = Open3.capture2(RUBY, "-e", "print RUBY_ENGINE")
    assert_equal(["mruby", true], [output, status.success?])
  end

  # CRuby版はこの2つで終了した。
  test "UTF-8でない行の後も続く" do
    result = converse(["\xFF\xFE", "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"\xFF\"}", Cases.request("ping")])
    assert_equal([-32_700, -32_700, nil], texts(result).map { it.dig("error", "code") })
    assert_equal(0, result["status"])
  end

  test "objectでない要素の後も続く" do
    first, second = texts(converse([[1, Cases.request("ping")], Cases.request("ping", id: 2)]))
    assert_equal([-32_600, nil], first.map { it.dig("error", "code") })
    assert_equal({ "jsonrpc" => "2.0", "id" => 2, "result" => {} }, second)
  end

  test "localeの無い環境でも同じ" do
    lines, replies = Cases.all.fetch("search queries")
    assert_equal(GOLDEN.fetch("search queries"), converse(lines, replies, environment: { "LANG" => nil, "LC_ALL" => "C", "LC_CTYPE" => nil }))
  end

  def assert_refused(esa, environment = {})
    result = converse([Cases.search({}), Cases.request("ping")], [Cases.posts], esa: esa, environment: environment)
    refused, ping = texts(result)
    assert_true(refused.dig("result", "isError"))
    assert_match(/certificate verify failed/, refused.dig("result", "content", 0, "text"))
    assert_equal({}, ping["result"])
    assert_equal([], result["requests"])
  end

  test "別のhostの証明書を拒む" do
    other = FakeEsa.new(certificate_host: "example.com")
    assert_refused(other)
  ensure
    other&.close
  end

  test "知らない認証局の証明書を拒む" do
    other = FakeEsa.new
    assert_refused(@esa, other.environment.slice("SSL_CERT_FILE"))
  ensure
    other&.close
  end

  test "つながらない時はtoolのerrorにして続く" do
    result = converse([Cases.search({}), Cases.request("ping")], environment: { "http_proxy" => "http://127.0.0.1:1" })
    assert_equal([true, nil], texts(result).map { it.dig("result", "isError") })
  end

  %w[TERM INT].each do |signal|
    test "入力を待つ間にSIG#{signal}で終わる" do
      Open3.popen3(*COMMAND) do |input, output, _errors, process|
        input.puts(JSON.generate(Cases.request("ping")))
        output.gets
        sleep 0.1
        Process.kill(signal, process.pid)
        assert_not_nil(process.join(5), "#{signal}の後も動いている")
        assert_equal(Signal.list[signal], process.value.termsig)
      ensure
        Process.kill("KILL", process.pid) if process.alive?
      end
    end
  end

  test "1行ごとにすぐ答える" do
    Open3.popen2(*COMMAND) do |input, output, _process|
      3.times do |id|
        input.puts(JSON.generate(Cases.request("ping", id: id)))
        assert_equal(id, JSON.parse(Timeout.timeout(5) { output.gets })["id"])
      end
    end
  end

  test "調べられないschemaは定義の時に断る" do
    script = <<~RUBY
      require "#{ROOT}/lib/mcp"
      [{ properties: { a: { type: "string", enum: ["x"] } } }, { properties: { a: { type: ["string", "null"] } } }].each do |schema|
        Class.new(MCP::Tool) { input_schema(schema) }
        puts "accepted"
      rescue ArgumentError => error
        puts error.message
      end
    RUBY
    output, = Open3.capture2(RUBY, "-e", script)
    assert_equal(["JSON Schema keywords not supported: enum", 'JSON Schema type not supported: ["string", "null"]'], output.lines(chomp: true))
  end

  # Keychain の代わりの command を置いた写しで、起動の script を最後まで動かす。
  def start_script(security)
    Dir.mktmpdir do |directory|
      Dir.mkdir(File.join(directory, "scripts"))
      %w[lib .picoruby scripts/mcp_server.rb].each { File.symlink(File.join(ROOT, it), File.join(directory, it)) }
      stand_in = File.join(directory, "security")
      File.write(stand_in, "#!/bin/sh\n#{security}\n", perm: 0o755)
      script = File.join(directory, "scripts/start_mcp.sh")
      File.write(script, File.read(File.join(ROOT, "scripts/start_mcp.sh")).gsub("/usr/bin/security", stand_in))
      yield ["/bin/bash", script]
    end
  end

  test "start_mcp.shはKeychainのtokenで起動する" do
    start_script(%([ "$*" = "find-generic-password -s esa-mcp-token -w" ] && echo from-keychain)) do |command|
      result = converse([Cases.search({})], [Cases.posts], command: command, environment: { "ESA_ACCESS_TOKEN" => nil })
      assert_equal(["Bearer from-keychain"], result["requests"].map { it["authorization"] })
    end
  end

  test "start_mcp.shはtokenが無ければ起動しない" do
    start_script("exit 44") do |command|
      result = converse([Cases.request("ping")], command: command)
      assert_equal([1, [], "ERROR: esa-mcp-token not found in Keychain\n"], result.values_at("status", "output", "errors"))
    end
  end
end
