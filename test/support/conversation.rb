require "digest"
require "json"
require "open3"
require "timeout"

# server を1つ起動し、行をまとめて送り、stdin を閉じて終わるまで読む。
module Conversation
  TOKEN = "test-token".freeze
  LONG = 4_000

  # test を動かす CRuby の RUBYOPT などを server に渡さない。
  CLEAN = %w[RUBYOPT RUBYLIB GEM_HOME GEM_PATH BUNDLE_GEMFILE BUNDLE_BIN_PATH BUNDLER_VERSION BUNDLER_SETUP].to_h { [it, nil] }.freeze

  module_function

  def run(command, lines, esa, environment: {}, directory: Dir.pwd)
    input = lines.map { |line| "#{line.is_a?(String) ? line : JSON.generate(line)}\n".b }.join
    output, errors, status = Timeout.timeout(60) do
      Open3.capture3({ **CLEAN, "ESA_ACCESS_TOKEN" => TOKEN }.merge(esa.environment, environment), *command, stdin_data: input, binmode: true, chdir: directory)
    end
    shorten("output" => output.force_encoding("UTF-8").lines(chomp: true), "errors" => errors.force_encoding("UTF-8"), "status" => status.exitstatus, "requests" => esa.requests)
  end

  # 長い文字列は、始めと長さと digest にする。記録を読める大きさに保つため。
  def shorten(value)
    case value
    when Hash then value.transform_values { shorten(it) }
    when Array then value.map { shorten(it) }
    when String then value.bytesize > LONG ? "#{value[0, 200]}... (#{value.bytesize} bytes, sha256 #{Digest::SHA256.hexdigest(value)})" : value
    else value
    end
  end
end
