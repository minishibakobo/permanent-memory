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

  # 動いた段を返す。build は compile した時だけ動く。
  def prepare(root: @root, environment: @environment, failing: nil, installing: nil)
    stages = []
    runner = lambda do |variables, *command|
      stage = { %w[bundle install] => :plugin, %w[bundle picoruby] => command[2]&.to_sym }.fetch(command.first(2), :gems)
      stages << stage
      raise "#{stage} failed" if stage == failing
      case stage
      when :plugin then installing&.call
      when :build
        @number = @number.to_i + 1
        Runtime::PROGRAMS.each { write(File.join(root, "picoruby/.bundle/picoruby/src/build/host/bin", it), "#{it} #{@number}", 0o755) }
      when :install
        write(File.join(root, ".picoruby/bin/picoruby"), File.read(variables.fetch("PICORUBY")), 0o755)
      end
    end
    Runtime.new(root, environment: environment, output: StringIO.new, runner: runner).prepare
    stages - [:plugin]
  end

  def programs(root = @root) = Runtime::PROGRAMS.map { File.read(File.join(root, ".picoruby/bin", it)) }

  test "入力が同じなら何もしない" do
    assert_equal([:build, :install, :gems], prepare)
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
    assert_equal([:build, :install, :gems], prepare)
    assert_equal(["picoruby 2", "mrbc 2"], programs)
  end

  %w[picoruby/Gemfile picoruby/Gemfile.lock picoruby/runtime.rb].each do |file|
    test "#{file}が変わればbuildする" do
      prepare
      write(File.join(@root, file), "second")
      assert_equal([:build, :install, :gems], prepare)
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
    assert_equal([:build, :install, :gems], prepare)
  end

  Runtime::BUILD_ENVIRONMENT.each do |name|
    test "#{name}が変わればbuildする" do
      prepare
      value = name == "CC" ? "#{@compiler} -m64" : "/changed"
      assert_equal([:build, :install, :gems], prepare(environment: @environment.merge(name => value)))
    end
  end

  %w[openssl libffi].each do |library|
    test "#{library}の版が変わればbuildする" do
      tool = File.join(@base, "tools/pkg-config")
      write(tool, "#!/bin/sh\necho 1\n", 0o755)
      environment = @environment.merge("PATH" => "#{File.dirname(tool)}:#{ENV["PATH"]}")
      prepare(environment: environment)
      write(tool, "#!/bin/sh\ncase \"$*\" in *#{library}) echo 2 ;; *) echo 1 ;; esac\n", 0o755)
      assert_equal([:build, :install, :gems], prepare(environment: environment))
    end
  end

  test "pkg-configの無いmachineでも用意できる" do
    Dir.mkdir(File.join(@base, "empty"))
    environment = @environment.merge("PATH" => File.join(@base, "empty"))
    assert_equal([:build, :install, :gems], prepare(environment: environment))
    assert_equal([], prepare(environment: environment))
  end

  test "言語の設定が違っても作り直さない" do
    write(@compiler, "#!/bin/sh\necho \"mycc 1 ${LC_ALL:-$LANG}\"\n", 0o755)
    prepare
    before = ENV["LANG"], ENV["LC_ALL"]
    ENV["LANG"] = ENV["LC_ALL"] = "ja_JP.UTF-8"
    assert_equal([], prepare)
  ensure
    ENV["LANG"], ENV["LC_ALL"] = before if before
  end

  test "Rubyの版は入力に入っている" do
    inputs = Runtime.new(@root, environment: @environment).build_inputs
    assert_equal([RUBY_DESCRIPTION, RbConfig::CONFIG["prefix"]], inputs["ruby"])
  end

  test "同じ入力の別のrepoはcacheのbinaryを使う" do
    prepare
    other = new_root("b")
    assert_equal([:install, :gems], prepare(root: other))
    assert_equal(programs, programs(other))
  end

  test "入力の違う別のrepoはcacheを使わない" do
    prepare
    other = new_root("b")
    write(File.join(other, "picoruby/Gemfile.lock"), "second")
    assert_equal([:build, :install, :gems], prepare(root: other))
  end

  test "元の入力に戻せば、元のbinaryに戻る" do
    prepare
    path = File.join(@root, "picoruby/Gemfile.lock")
    first = File.read(path)
    File.write(path, "second")
    prepare
    File.write(path, first)
    assert_equal([:install, :gems], prepare)
    assert_equal(["picoruby 1", "mrbc 1"], programs)
  end

  test "bundle installがlockを書き足しても、次は何もしない" do
    lock = File.join(@root, "picoruby/Gemfile.lock")
    prepare(installing: -> { File.write(lock, "platform added") })
    assert_equal([], prepare)
  end

  Runtime::PROGRAMS.each do |program|
    test "cacheの#{program}が壊れていれば使わない" do
      prepare
      File.write(Runtime.new(@root, environment: @environment).cached(program), "broken")
      assert_equal([:build, :install, :gems], prepare(root: new_root("b")))
    end
  end

  test "途中で止まった後で元の入力に戻しても、作り直す" do
    prepare
    path = File.join(@root, "picoruby/Gemfile.lock")
    first = File.read(path)
    File.write(path, "second")
    assert_raise(RuntimeError) { prepare(failing: :install) }
    File.write(path, first)
    assert_equal([:install], prepare)
  end

  test "途中で止まれば、次は続きから作る" do
    assert_raise(RuntimeError) { prepare(failing: :build) }
    assert_raise(RuntimeError) { prepare(failing: :gems) }
    assert_equal([:gems], prepare)
    write(File.join(@root, "picoruby/Gemfile.lock"), "second")
    assert_raise(RuntimeError) { prepare(failing: :build) }
    assert_equal([:build, :install, :gems], prepare)
  end
end
