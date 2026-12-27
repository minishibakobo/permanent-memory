require_relative "picoruby/runtime"

desc "PicoRuby と gem を .picoruby に用意する (入力が変わった時だけ作る)"
task :runtime do
  Runtime.new(__dir__).prepare
end

namespace :test do
  task :runtime do
    ruby "test/runtime_test.rb", "--parallel=thread"
  end

  task server: "^runtime" do
    ruby "test/server_test.rb", "--parallel=thread"
  end
end

desc "server と、その用意の仕方を並べて調べる"
multitask test: %w[test:runtime test:server]

task default: :test
