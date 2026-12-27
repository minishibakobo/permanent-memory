RUNTIME = ".picoruby/bin/ruby".freeze
BUILD = { "BUNDLE_GEMFILE" => File.expand_path("picoruby/Gemfile", __dir__) }.freeze

file RUNTIME => FileList["picoruby/Gemfile*", "Gemfile*"] do
  sh BUILD, "bundle", "install"
  sh BUILD, "bundle", "picoruby", "install", File.expand_path(".picoruby", __dir__)
  # .picoruby/bin/bundle は PATH の ruby で動くので、PicoRuby を名指しする。
  sh RUNTIME, ".picoruby/bin/bundle", "install"
end

desc "PicoRuby を .picoruby に build し、gem を入れる"
task runtime: RUNTIME

desc "PicoRuby 版の server を調べる"
task test: :runtime do
  ruby "test/server_test.rb"
end

task default: :test
