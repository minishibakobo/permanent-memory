require "open3"
require "test/unit"

# commit する file に、出してはいけない物が混ざっていないか。
class ContentsTest < Test::Unit::TestCase
  ROOT = File.expand_path("..", __dir__)
  FORBIDDEN = {
    "鍵やtokenの形" => /-----BEGIN [A-Z ]*PRIVATE KEY|\b(?:gh[pousr]_|github_pat_|xox[abp]-|AKIA)\w{8,}|\bBearer [\w.~+-]{20,}/,
    "64桁の16進数 (esaのtokenの形)" => /(?<!sha256=)(?<!sha256 )\b\h{64}\b/,
    "個人のhome" => %r{/(?:Users|home)/[a-z][\w.-]*}
  }.freeze

  def self.files
    output, = Open3.capture2("git", "ls-files", "-z", "--cached", "--others", "--exclude-standard", chdir: ROOT)
    output.split("\0").select { File.file?(File.join(ROOT, it)) }
  end

  def found(text) = FORBIDDEN.select { |_, pattern| text.scrub.match?(pattern) }.keys

  test "commitするfileに混入が無い" do
    files = self.class.files
    assert_include(files, "scripts/mcp_server.rb")
    assert_equal({}, files.to_h { [it, found(File.read(File.join(ROOT, it), encoding: "UTF-8"))] }.reject { |_, names| names.empty? })
  end

  # RuboCop は対象が0件でも合格する。Ruby の file がどれも、RuboCop か mrbc の対象になっているかを見る。
  test "静的検査から漏れるRubyのfileが無い" do
    linted, status = Open3.capture2({ "BUNDLE_GEMFILE" => File.join(__dir__, "Gemfile") }, "bundle", "exec", "rubocop", "--list-target-files", chdir: ROOT)
    assert_true(status.success?)
    compiled = Dir.glob("scripts/**/*.rb", base: ROOT)
    assert_equal([], linted.lines(chomp: true) & compiled)
    ruby = self.class.files.grep(/\.rb\z|(\A|\/)(Gemfile|Rakefile)\z/)
    assert_equal(ruby.sort, (linted.lines(chomp: true) + compiled).grep_v(/\A\.rubocop/).sort)
  end

  # 見本は、この file 自身が検査に掛からないよう組み立てる。
  test "混入を見つける" do
    samples = ["-----BEGIN RSA PRIVATE" + " KEY-----", "ghp" + "_0123456789abcdef", "Bearer " + ("a1" * 12), "0f" * 32, "/Users" + "/someone/repo"]
    assert_equal([1] * samples.size, samples.map { found(it).size })
  end
end
