require_relative "picoruby/runtime"

PICORUBY_CODE = Dir.glob("scripts/**/*.rb", base: __dir__).freeze
LINT = { "BUNDLE_GEMFILE" => File.expand_path("test/Gemfile", __dir__) }.freeze

desc "PicoRuby と gem を .picoruby に用意する (入力が変わった時だけ作る)"
task :runtime do
  Runtime.new(__dir__).prepare
end

namespace :test do
  task :tools do
    sh(LINT, "bundle check >/dev/null 2>&1 || bundle install", verbose: false)
  end

  # CRuby で動く code の誤り。
  task lint: :tools do
    sh LINT, "bundle", "exec", "rubocop"
  end

  # commit する file への混入と、静的検査から漏れる file。
  task contents: :tools do
    ruby "test/contents_test.rb"
  end

  multitask static: %i[lint contents]

  # PicoRuby で動く code の構文。
  task compile: "^runtime" do
    sh ".picoruby/bin/mrbc", "-c", *PICORUBY_CODE
  end

  # .picoruby を作り直す条件。
  task :runtime do
    ruby "test/runtime_test.rb", "--parallel=thread"
  end

  # PicoRuby で動かす server: 起動、server の振る舞い、SDK。
  task server: :compile do
    ruby "-r./test/start_test.rb", "-r./test/sdk_test.rb", "test/server_test.rb", "--parallel=thread"
  end

  multitask behavior: %i[runtime server]
end

desc "静的検査の後、残りを並べて調べる"
task test: %w[test:static test:behavior]

task default: :test
