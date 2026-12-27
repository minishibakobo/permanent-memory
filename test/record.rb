# server の応答を file に記録する。
#
#   ruby test/record.rb <file> <server を起動する command>
#
# golden.json: 置き換える前の CRuby 版 (commit f2e825d の scripts/mcp_server.rb と Gemfile.lock) の記録。
#   CRuby 4.1.0 で、json だけ 2.18.0 に固定した。json-schema 6.2.0 が json 3 で起動しないため。
# golden_mcp_1.15.json: 今の server を CRuby 4.1.0 で動かした記録のうち、golden.json と違う組。
#   ruby test/record.rb test/golden_mcp_1.15.json --except test/golden.json bundle exec ruby scripts/mcp_server.rb
require_relative "support/cases"
require_relative "support/conversation"
require_relative "support/fake_esa"

Encoding.default_external = Encoding::UTF_8
file, *command = ARGV
except = {}
if command.first == "--except"
  command.shift
  except = JSON.parse(File.read(command.shift))
end
esa = FakeEsa.new
recorded = Cases.all.to_h do |name, (lines, replies)|
  esa.script(replies || [])
  [name, Conversation.run(command, lines, esa)]
end
File.write(file, "#{JSON.pretty_generate(recorded.reject { |name, result| except[name] == result })}\n")
