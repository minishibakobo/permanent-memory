# server を CRuby で動かし、応答を記録する。PicoRuby 版の test がこれと比べる。
#
#   ruby test/record.rb sdk bundle exec ruby scripts/mcp_server.rb      # golden_sdk.json
#   ruby test/record.rb server bundle exec ruby scripts/mcp_server.rb   # golden_server.json
#
# golden_server.json の中身は、PicoRuby に置き換える前の server (commit f2e825d、mcp 0.10.0) の応答とも同じ。
# 違うのは、mcp 1.15.0 が tools/list の inputSchema に足す $schema だけ。
require_relative "support/conversation"
require_relative "support/fake_esa"
require_relative "support/sdk_cases"
require_relative "support/server_cases"

Encoding.default_external = Encoding::UTF_8
layer, *command = ARGV
cases = { "sdk" => SdkCases, "server" => ServerCases }.fetch(layer).all
esa = FakeEsa.new
golden = cases.to_h do |name, (lines, replies)|
  esa.script(replies || [])
  [name, Conversation.run(command, lines, esa)]
end
File.write(File.join(__dir__, "golden_#{layer}.json"), "#{JSON.pretty_generate(golden)}\n")
