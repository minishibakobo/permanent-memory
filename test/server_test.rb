require_relative "support/server_cases"
require_relative "support/server_test_case"

# この server の振る舞い: tool、esa への request、TLS、process としての動き。
class ServerTest < ServerTestCase
  include Messages

  compare_with("golden_server.json", ServerCases.all)

  test "localeの無い環境でも同じ" do
    lines, replies = ServerCases.all.fetch("search queries")
    expected = JSON.parse(File.read(File.join(__dir__, "golden_server.json"))).fetch("search queries")
    assert_equal(expected, converse(lines, replies, environment: { "LANG" => nil, "LC_ALL" => "C", "LC_CTYPE" => nil }))
  end

  def assert_refused(esa, environment = {})
    result = converse([search({}), request("ping")], [posts], esa: esa, environment: environment)
    refused, ping = answers(result)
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

  # 認証局の file の場所は OS で違う。見つからずに検証を省いていないことを見る。
  test "SSL_CERT_FILEが無ければOSの認証局で検証する" do
    assert_refused(@esa, { "SSL_CERT_FILE" => nil })
  end

  test "つながらない時はtoolのerrorにして続く" do
    result = converse([search({}), request("ping")], environment: { "http_proxy" => "http://127.0.0.1:1" })
    assert_equal([true, nil], answers(result).map { it.dig("result", "isError") })
  end

  %w[TERM INT].each do |signal|
    test "入力を待つ間にSIG#{signal}で終わる" do
      Open3.popen3(Conversation::CLEAN, *COMMAND, chdir: ROOT) do |input, output, _errors, process|
        input.puts(JSON.generate(request("ping")))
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
    Open3.popen2(Conversation::CLEAN, *COMMAND, chdir: ROOT) do |input, output, _process|
      3.times do |id|
        input.puts(JSON.generate(request("ping", id: id)))
        assert_equal(id, JSON.parse(Timeout.timeout(5) { output.gets })["id"])
      end
    end
  end
end
