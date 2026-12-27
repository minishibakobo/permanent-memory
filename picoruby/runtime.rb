require "digest"
require "fileutils"
require "json"
require "open3"
require "rbconfig"

# .picoruby (PicoRuby と server の gem) を、入力が変わった時だけ作り直す。
# 入力は中身の指紋で比べる。file の時刻は見ない。
#
# build した binary は指紋を名前にして cache に置く。同じ指紋の server は、別の repo や clone でも
# それを使い、同じ物を2度 build しない。
class Runtime
  # C の compiler と build の script が読む環境変数。
  BUILD_ENVIRONMENT = %w[
    CC CXX AR LD CFLAGS CXXFLAGS CPPFLAGS LDFLAGS CPATH C_INCLUDE_PATH LIBRARY_PATH PKG_CONFIG_PATH
    SDKROOT MACOSX_DEPLOYMENT_TARGET PICORUBY PICORB_DEBUG PICORB_NO_LIBC_ALLOC SPINEL
  ].freeze

  attr_reader :directory

  def initialize(root, environment: ENV.to_h, output: $stdout, runner: nil)
    @root = root
    @environment = environment
    @output = output
    @runner = runner || ->(variables, *command) { system(variables, *command, chdir: root, exception: true) }
    @directory = File.join(root, ".picoruby")
    @cache = File.join(environment["XDG_CACHE_HOME"] || File.join(Dir.home, ".cache"), "picoruby-mcp-server")
  end

  def prepare
    build unless current?("build", build_inputs)
    install_gems unless current?("gems", gem_inputs)
  end

  def build_inputs = { "files" => digests("picoruby/Gemfile", "picoruby/Gemfile.lock", "picoruby/runtime.rb"), **tools }

  def gem_inputs = { "build" => fingerprint(build_inputs), "files" => digests("Gemfile", "Gemfile.lock") }

  def fingerprint(inputs) = Digest::SHA256.hexdigest(JSON.generate(inputs))

  def cached_binary = File.join(@cache, fingerprint(build_inputs), "picoruby")

  private

  def build
    start("build", build_inputs)
    variables = { "BUNDLE_GEMFILE" => File.join(@root, "picoruby/Gemfile") }
    @runner.call(variables, "bundle", "install")
    binary = usable(cached_binary)
    @output.puts(binary ? "PicoRuby: #{binary}" : "PicoRuby: build")
    @runner.call(binary ? variables.merge("PICORUBY" => binary) : variables, "bundle", "picoruby", "install", @directory)
    keep(File.join(@directory, "bin/picoruby")) unless binary || @environment["PICORUBY"]
    finish("build", build_inputs)
  end

  def install_gems
    start("gems", gem_inputs)
    # .picoruby/bin/bundle は PATH の ruby で動くので、PicoRuby を名指しする。
    @runner.call({ "BUNDLE_GEMFILE" => File.join(@root, "Gemfile") }, File.join(@directory, "bin/ruby"), File.join(@directory, "bin/bundle"), "install")
    finish("gems", gem_inputs)
  end

  # 途中で止まった物を次に使わないよう、記録は始める前に消し、終わってから書く。
  def start(name, inputs)
    before = recorded(name)
    changed = before ? inputs.keys.reject { before[it] == JSON.parse(JSON.generate(inputs[it])) } : ["no record"]
    @output.puts("#{name}: #{changed.join(", ")}")
    FileUtils.rm_f(record(name))
  end

  def finish(name, inputs) = File.write(record(name), JSON.pretty_generate(inputs))

  def current?(name, inputs) = recorded(name) == JSON.parse(JSON.generate(inputs))

  def recorded(name)
    JSON.parse(File.read(record(name)))
  rescue Errno::ENOENT, JSON::ParserError
    nil
  end

  def record(name) = File.join(@directory, "#{name}.json")

  def keep(binary)
    directory = File.dirname(cached_binary)
    FileUtils.mkdir_p(directory)
    temporary = "#{cached_binary}.#{Process.pid}"
    FileUtils.cp(binary, temporary, preserve: true)
    File.write("#{cached_binary}.sha256", Digest::SHA256.file(temporary).hexdigest)
    File.rename(temporary, cached_binary)
  end

  def usable(binary)
    binary if File.file?(binary) && File.file?("#{binary}.sha256") && Digest::SHA256.file(binary).hexdigest == File.read("#{binary}.sha256")
  end

  def tools
    @tools ||= {
      "ruby" => [RUBY_DESCRIPTION, RbConfig::CONFIG.fetch("prefix")],
      "compilers" => [@environment["CC"] || "gcc", @environment["CXX"] || "g++", "cc", @environment["AR"] || "ar", @environment["LD"] || "ld"].map { version(it) },
      "libraries" => %w[openssl libffi].map { [it, capture("pkg-config", "--modversion", "--cflags", "--libs", it)] },
      "environment" => @environment.slice(*BUILD_ENVIRONMENT)
    }
  end

  def digests(*paths) = paths.to_h { [it, Digest::SHA256.file(File.join(@root, it)).hexdigest] }

  def version(command)
    path = capture("sh", "-c", "command -v -- \"$1\"", "sh", command.split.first)
    [command, path, capture(*command.split, "--version")]
  end

  def capture(*command)
    output, = Open3.capture2e(@environment.slice("PATH", *BUILD_ENVIRONMENT), *command)
    output
  rescue Errno::ENOENT
    nil
  end
end
