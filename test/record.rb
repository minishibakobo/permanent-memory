# server を CRuby で動かし、応答を記録する。PicoRuby 版の test がこれと比べる。
#
#   ruby test/record.rb sdk bundle exec ruby scripts/mcp_server.rb      # golden_sdk.json
#   ruby test/record.rb server bundle exec ruby scripts/mcp_server.rb   # golden_server.json
#
# 記録し直した時は、git diff で、変えたかった応答だけが変わったことを見る。
#
# PicoRuby に置き換える前の server (commit f2e825d、mcp 0.10.0) と違うのは次だけ。
# - tools/list: mcp 1.15.0 が足す $schema、additionalProperties、検索の件数の説明
# - 検索も、esa に断られたら error を返す
# - esa の応答が失敗で、本文に error が無い時は、HTTP の status を error にする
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
