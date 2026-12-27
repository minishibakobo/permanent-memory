require "fileutils"
require "stringio"
require "test/unit"
require "tmpdir"
require_relative "../picoruby/runtime"

# 作り直しの要る時だけ作り直し、古い物を使わないことを、command の代役で調べる。
class RuntimeTest < Test::Unit::TestCase
  FILES = %w[Gemfile Gemfile.lock picoruby/Gemfile picoruby/Gemfile.lock picoruby/runtime.rb].freeze

  def setup
    @base = Dir.mktmpdir
    @root = new_root("a")
    @compiler = write(File.join(@base, "bin/mycc"), "#!/bin/sh\necho mycc 1\n", 0o755)
    @environment = { "XDG_CACHE_HOME" => File.join(@base, "cache"), "PATH" => ENV["PATH"], "CC" => @compiler }
    @commands = []
  end

  def teardown = FileUtils.remove_entry(@base)

  def new_root(name)
    File.join(@base, name).tap { |root| FILES.each { write(File.join(root, it), "first #{it}") } }
  end

  def write(path, content, mode = 0o644)
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, content)
    File.chmod(mode, path)
    path
  end

  # 動いた段を返す。build は compile した時、copy は cache の binary を使った時。
  def prepare(root: @root, environment: @environment, failing: nil)
    stages = []
    runner = lambda do |variables, *command|
      stage = command[1] == "picoruby" ? (variables["PICORUBY"] ? :copy : :build) : (command.first == "bundle" ? :plugin : :gems)
      stages << stage
      raise "#{stage} failed" if stage == failing
      if stage == :build || stage == :copy
        source = variables["PICORUBY"]
        write(File.join(root, ".picoruby/bin/picoruby"), source ? File.read(source) : "binary #{@number = @number.to_i + 1}", 0o755)
      end
    end
    Runtime.new(root, environment: environment, output: StringIO.new, runner: runner).prepare
    stages - [:plugin]
  end

  def binary(root = @root) = File.read(File.join(root, ".picoruby/bin/picoruby"))

  test "入力が同じなら何もしない" do
    assert_equal([:build, :gems], prepare)
    assert_equal([], prepare)
  end

  test "時刻だけの違いでは作り直さない" do
    prepare
    [*FILES.map { File.join(@root, it) }, @compiler].each { File.utime(Time.now + 60, Time.now + 60, it) }
    assert_equal([], prepare)
  end

  test "中身が変われば、時刻が古くても作り直す" do
    prepare
    path = File.join(@root, "picoruby/Gemfile.lock")
    time = File.mtime(path) - 3600
    File.write(path, "second")
    File.utime(time, time, path)
    assert_equal([:build, :gems], prepare)
    assert_equal("binary 2", binary)
  end

  %w[picoruby/Gemfile picoruby/Gemfile.lock picoruby/runtime.rb].each do |file|
    test "#{file}が変わればbuildする" do
      prepare
      write(File.join(@root, file), "second")
      assert_equal([:build, :gems], prepare)
    end
  end

  %w[Gemfile Gemfile.lock].each do |file|
    test "#{file}が変わればgemだけ入れ直す" do
      prepare
      write(File.join(@root, file), "second")
      assert_equal([:gems], prepare)
    end
  end

  test "同じpathのcompilerの版が変わればbuildする" do
    prepare
    write(@compiler, "#!/bin/sh\necho mycc 2\n", 0o755)
    assert_equal([:build, :gems], prepare)
  end

  Runtime::BUILD_ENVIRONMENT.each do |name|
    test "#{name}が変わればbuildする" do
      prepare
      value = name == "CC" ? "#{@compiler} -m64" : "/changed"
      assert_equal([:build, :gems], prepare(environment: @environment.merge(name => value)))
    end
  end

  test "Rubyの版は入力に入っている" do
    inputs = Runtime.new(@root, environment: @environment).build_inputs
    assert_equal([RUBY_DESCRIPTION, RbConfig::CONFIG["prefix"]], inputs["ruby"])
  end

  test "同じ入力の別のrepoはcacheのbinaryを使う" do
    prepare
    other = new_root("b")
    assert_equal([:copy, :gems], prepare(root: other))
    assert_equal(binary, binary(other))
  end

  test "入力の違う別のrepoはcacheを使わない" do
    prepare
    other = new_root("b")
    write(File.join(other, "picoruby/Gemfile.lock"), "second")
    assert_equal([:build, :gems], prepare(root: other))
  end

  test "元の入力に戻せば、元のbinaryに戻る" do
    prepare
    path = File.join(@root, "picoruby/Gemfile.lock")
    first = File.read(path)
    File.write(path, "second")
    prepare
    File.write(path, first)
    assert_equal([:copy, :gems], prepare)
    assert_equal("binary 1", binary)
  end

  test "bundle installがlockを書き足しても、次は何もしない" do
    runner = ->(_variables, *command) { File.write(File.join(@root, "picoruby/Gemfile.lock"), "platform added") if command == %w[bundle install] }
    FileUtils.mkdir_p(File.join(@root, ".picoruby/bin"))
    write(File.join(@root, ".picoruby/bin/picoruby"), "binary")
    Runtime.new(@root, environment: @environment, output: StringIO.new, runner: runner).prepare
    assert_equal([], prepare)
  end

  test "壊れたcacheは使わない" do
    prepare
    cached = Dir.glob(File.join(@base, "cache/**/picoruby")).find { File.file?(it) }
    File.write(cached, "broken")
    assert_equal([:build, :gems], prepare(root: new_root("b")))
  end

  test "途中で止まれば、次は続きから作る" do
    assert_raise(RuntimeError) { prepare(failing: :build) }
    assert_raise(RuntimeError) { prepare(failing: :gems) }
    assert_equal([:gems], prepare)
    write(File.join(@root, "picoruby/Gemfile.lock"), "second")
    assert_raise(RuntimeError) { prepare(failing: :build) }
    assert_equal([:build, :gems], prepare)
  end
end
