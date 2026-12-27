# test/golden.json を書く。記録の元は CRuby 版 (commit f2e825d の scripts/mcp_server.rb) で、
# mcp 0.10.0, json-schema 6.2.0, json 2.18.0 を CRuby 4.1.0 で動かした。
# json 3 では json-schema 6.2.0 が起動しないので、CRuby 4.0 に付く 2.18.0 にしてある。
#
#   ruby test/record.rb <server を起動する command>
require_relative "support/cases"
require_relative "support/conversation"
require_relative "support/fake_esa"

Encoding.default_external = Encoding::UTF_8
esa = FakeEsa.new
golden = Cases.all.transform_values do |lines, replies = []|
  esa.script(replies)
  Conversation.run(ARGV, lines, esa)
end
File.write(File.join(__dir__, "golden.json"), "#{JSON.pretty_generate(golden)}\n")
