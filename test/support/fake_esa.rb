require "fileutils"
require "json"
require "openssl"
require "socket"
require "tmpdir"
require "zlib"

# api.esa.io の代役。HTTPS proxy として CONNECT を受け、その場で TLS を終端する。
# server 側の code は本番と同じ URL・証明書検証・host 名検証のまま通る。
class FakeEsa
  HOST = "api.esa.io".freeze
  REPLIES = { 200 => "OK", 201 => "Created", 400 => "Bad Request", 401 => "Unauthorized", 404 => "Not Found", 429 => "Too Many Requests", 502 => "Bad Gateway" }.freeze

  attr_reader :requests

  def initialize(certificate_host: HOST)
    @key = OpenSSL::PKey::EC.generate("prime256v1")
    @certificate = certificate(certificate_host)
    @directory = Dir.mktmpdir("fake-esa")
    File.write(File.join(@directory, "ca.pem"), @certificate.to_pem)
    @listener = TCPServer.new("127.0.0.1", 0)
    @replies = []
    @requests = []
    @thread = Thread.new { serve }
    @thread.abort_on_exception = true
  end

  def script(replies)
    @replies = replies.dup
    @requests = []
  end

  def environment
    { "http_proxy" => "http://127.0.0.1:#{@listener.addr[1]}", "no_proxy" => nil, "NO_PROXY" => nil, "SSL_CERT_FILE" => File.join(@directory, "ca.pem") }
  end

  def close
    @thread.kill
    @listener.close
    FileUtils.remove_entry(@directory)
  end

  private

  def certificate(host)
    OpenSSL::X509::Certificate.new.tap do |cert|
      cert.version = 2
      cert.serial = 1
      cert.subject = cert.issuer = OpenSSL::X509::Name.parse("/CN=#{host}")
      cert.public_key = @key
      cert.not_before = Time.now - 3600
      cert.not_after = Time.now + 86_400
      extensions = OpenSSL::X509::ExtensionFactory.new(cert, cert)
      cert.add_extension(extensions.create_extension("basicConstraints", "CA:TRUE", true))
      cert.add_extension(extensions.create_extension("subjectAltName", "DNS:#{host}"))
      cert.sign(@key, "SHA256")
    end
  end

  def serve
    context = OpenSSL::SSL::SSLContext.new
    context.cert = @certificate
    context.key = @key
    loop do
      client = @listener.accept
      begin
        accept(client, context)
      rescue OpenSSL::SSL::SSLError, SystemCallError, IOError
        nil
      ensure
        client.close
      end
    end
  end

  def accept(client, context)
    target = client.gets.to_s.split[1]
    nil until client.gets.to_s.chomp.empty?
    client.write("HTTP/1.1 200 Connection established\r\n\r\n")
    tls = OpenSSL::SSL::SSLSocket.new(client, context)
    tls.accept
    answer(tls, target)
    tls.close
  end

  def answer(tls, target)
    verb, path, = tls.gets.to_s.split
    headers = {}
    while (line = tls.gets) && line != "\r\n"
      name, value = line.chomp.split(": ", 2)
      headers[name.downcase] = value
    end
    body = tls.read(headers["content-length"].to_i).force_encoding("UTF-8")
    @requests << {
      "to" => target, "verb" => verb, "path" => path,
      "authorization" => headers["authorization"], "content-type" => headers["content-type"],
      "body" => body.empty? ? nil : JSON.parse(body)
    }
    reply(tls, @replies.shift || { "status" => 404, "json" => { "error" => "not_found", "message" => "no reply is left" } })
  end

  def reply(tls, reply)
    return if reply["hang_up"]
    status = reply.fetch("status", 200)
    body = (reply["text"] || JSON.generate(reply["json"])).b
    head = "HTTP/1.1 #{status} #{REPLIES.fetch(status)}\r\nContent-Type: application/json; charset=utf-8\r\nConnection: close\r\n"
    if reply["gzip"]
      body = Zlib.gzip(body)
      head << "Content-Encoding: gzip\r\n"
    end
    if reply["chunked"]
      tls.write("#{head}Transfer-Encoding: chunked\r\n\r\n")
      body.scan(/.{1,1000}/mn) { |part| tls.write("#{part.bytesize.to_s(16)}\r\n", part, "\r\n") }
      tls.write("0\r\n\r\n")
    else
      tls.write("#{head}Content-Length: #{body.bytesize}\r\n\r\n", body)
    end
  end
end
