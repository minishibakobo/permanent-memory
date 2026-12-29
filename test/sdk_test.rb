require_relative "support/sdk_cases"
require_relative "support/server_test_case"

# 公式の SDK (mcp gem) が、PicoRuby でも CRuby と同じに動くか。
class SdkTest < ServerTestCase
  compare_with("golden_sdk.json", SdkCases.all)

  test "PicoRubyで動いている" do
    output, status = Open3.capture2(Conversation::CLEAN, RUBY, "-e", "print RUBY_DESCRIPTION[/\\A\\w+/]")
    assert_equal(["picoruby", true], [output, status.success?])
  end
end
