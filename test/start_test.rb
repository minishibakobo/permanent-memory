require_relative "support/messages"
require_relative "support/server_test_case"

# scripts/start_mcp.sh: Keychain から token を取り、server を起動するまで。
class StartTest < ServerTestCase
  include Messages

  # Keychain の代わりの command を置いた写しを、Claude Desktop と同じく repo の外から起動する。
  def start(security, lines, replies = [], built: true)
    Dir.mktmpdir do |directory|
      Dir.mkdir(File.join(directory, "scripts"))
      links = %w[Gemfile Gemfile.lock scripts/mcp_server.rb]
      links << ".picoruby" if built
      links.each { File.symlink(File.join(ROOT, it), File.join(directory, it)) }
      stand_in = File.join(directory, "security")
      File.write(stand_in, "#!/bin/sh\n#{security}\n", perm: 0o755)
      script = File.join(directory, "scripts/start_mcp.sh")
      File.write(script, File.read(File.join(ROOT, "scripts/start_mcp.sh"), encoding: "UTF-8").gsub("/usr/bin/security", stand_in))
      @esa.script(replies)
      Conversation.run(["/bin/bash", script], lines, @esa, environment: { "ESA_ACCESS_TOKEN" => nil }, directory: "/")
    end
  end

  test "Keychainのtokenで、どのdirectoryからでも起動する" do
    result = start(%([ "$*" = "find-generic-password -s esa-mcp-token -w" ] && echo from-keychain), [search({})], [posts])
    assert_equal(["Bearer from-keychain"], result["requests"].map { it["authorization"] }, result["errors"])
  end

  test "tokenが無ければ起動しない" do
    result = start("exit 44", [request("ping")])
    assert_equal([1, [], "ERROR: esa-mcp-token not found in Keychain\n"], result.values_at("status", "output", "errors"))
  end

  test "PicoRubyが無ければ作り方を示して起動しない" do
    result = start("echo from-keychain", [request("ping")], built: false)
    assert_equal([1, [], "ERROR: PicoRuby is not built. Run: rake runtime\n"], result.values_at("status", "output", "errors"))
  end
end
