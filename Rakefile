RUNTIME = ".picoruby/bin/ruby".freeze

file RUNTIME => "Gemfile" do
  Bundler.with_unbundled_env { sh "bundle", "picoruby", "install", ".picoruby" }
end

desc "PicoRuby を .picoruby に build する"
task runtime: RUNTIME

desc "PicoRuby 版の server を調べる"
task test: :runtime do
  ruby "test/server_test.rb"
end

task default: :test
