require "test/unit"
require_relative "conversation"
require_relative "fake_esa"

# .picoruby の PicoRuby で server を起動して調べる test の土台。
class ServerTestCase < Test::Unit::TestCase
  ROOT = File.expand_path("../..", __dir__)
  RUBY = File.join(ROOT, ".picoruby/bin/ruby")
  COMMAND = [RUBY, "-rbundler/setup", File.join(ROOT, "scripts/mcp_server.rb")].freeze

  # -r で読んだ後に default_external が locale の物へ戻るので、encoding はここで決める。
  def self.read_golden(file) = JSON.parse(File.read(File.join(ROOT, "test", file), encoding: "UTF-8"))

  # 記録した応答と比べる test を、組ごとに1つ作る。
  def self.compare_with(file, cases)
    raise ArgumentError, "no cases for #{file}" if cases.empty?
    golden = read_golden(file)
    test("#{file}と組の名前がそろっている") { assert_equal(golden.keys, cases.keys) }
    cases.each do |name, (lines, replies)|
      test("記録と同じ: #{name}") { assert_equal(golden.fetch(name), converse(lines, replies || [])) }
    end
  end

  def setup
    @esa = FakeEsa.new
  end

  def teardown
    @esa.close
  end

  def converse(lines, replies = [], esa: @esa, command: COMMAND, **options)
    esa.script(replies)
    Conversation.run(command, lines, esa, directory: ROOT, **options)
  end

  def answers(result) = result["output"].map { JSON.parse(it) }
end
