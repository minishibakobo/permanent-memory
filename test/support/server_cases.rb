require_relative "messages"

# この server の振る舞い: 3つの tool、esa への request、esa の応答の扱い。
# 名前 => [送る行, esa の応答]
module ServerCases
  extend Messages
  include Messages

  module_function

  def all = session.merge(searching, creating, updating, transport)

  def session
    {
      "session" => [[
        request("initialize", { "protocolVersion" => "2025-06-18", "capabilities" => {}, "clientInfo" => { "name" => "test", "version" => "0" } }),
        { "jsonrpc" => "2.0", "method" => "notifications/initialized" },
        request("tools/list", {}, id: "list-1"), request("ping", id: 2), search({}).merge("id" => 3)
      ], [posts(POST)]]
    }
  end

  def searching
    {
      "search" => [[search({}), search({ "query" => "ruby" }), tool("permanent_memory_search", nil)], [posts(POST, POST.merge("number" => 13, "body_md" => "")), posts(POST), posts]],
      "search queries" => [["  前後の空白 ", " ", "", "a+b&c=d%20#x", "tag:ruby -in:Archived \"完全 一致\"", "改\n行", "🧠~*.-_"].map { search({ "query" => it }) }, Array.new(7) { posts }],
      "search with odd posts" => [[search({}), search({}), search({}), search({}), search({})], [posts({}), { "json" => {} }, { "json" => { "posts" => nil } }, { "json" => [] }, { "json" => { "posts" => [1] } }]],
      "search refused" => [[search({}), search({})], [{ "status" => 401, "json" => { "error" => "unauthorized", "message" => "Unauthorized" } }, { "status" => 429, "json" => { "error" => "too_many_requests", "message" => "Too Many Requests" } }]],
      "search of long posts" => [[search({}), search({})], [posts(POST.merge("body_md" => LONG)), posts(*Array.new(20) { |n| POST.merge("number" => n, "body_md" => "#{n}: #{LONG[0, 3_000]}") })]]
    }
  end

  def creating
    done = { "status" => 201, "json" => POST }
    {
      "create" => [[create(NEW), create(NEW.merge("extra_tags" => %w[ruby 永続 ruby])), create(NEW.merge("extra_tags" => [])), create({ "title" => "", "body_md" => "" })], Array.new(4) { done }],
      "create a long post" => [[create(NEW.merge("body_md" => LONG))], [done]],
      "create characters" => [[create(NEW.merge("body_md" => "\u2028\u2029\u0000\u0001\u007f\r\n\\u0041 </script> 𠮷 e\u0301 ｶﾞ"))], [done]],
      "create refused" => [[create(NEW), create(NEW), create(NEW)], [{ "status" => 502, "json" => {} }, { "status" => 400, "json" => { "error" => "bad_request", "message" => "不正なリクエスト" } }, { "json" => {} }]]
    }
  end

  def updating
    {
      "update" => [[update(CHANGE)], [{ "json" => POST }, { "json" => POST.merge("name" => "[a] 更新") }]],
      "update by the creator" => [[update(CHANGE), update(CHANGE)], [
        { "json" => POST.merge("updated_by" => nil, "tags" => ["ruby"]) }, { "json" => POST },
        { "json" => POST.merge("updated_by" => nil, "created_by" => nil, "tags" => nil, "revision_number" => nil, "body_md" => nil) }, { "json" => POST }
      ]],
      "update refused" => [[update(CHANGE), update(CHANGE), update(CHANGE)], [{ "status" => 502, "text" => "<html>" }, { "status" => 404, "json" => NOT_FOUND }, { "json" => POST }, { "status" => 400, "json" => { "error" => "conflict", "message" => "競合" } }]],
      "update numbers" => [[update(CHANGE.merge("post_number" => 12.0)), update(CHANGE.merge("post_number" => -1)), update(CHANGE.merge("post_number" => 0)), update(CHANGE.merge("post_number" => 99_999_999_999_999_999_999))], Array.new(4) { { "status" => 404, "json" => NOT_FOUND } }],
      "update a long post" => [[update(CHANGE.merge("body_md" => LONG))], [{ "json" => POST.merge("body_md" => LONG) }, { "json" => POST }]]
    }
  end

  def transport
    {
      "replies that are no JSON" => [[search({}), create(NEW), update(CHANGE), search({})], [{ "status" => 502, "text" => "<html>Bad Gateway</html>" }, { "text" => "" }, { "text" => "{\"number\": 1" }, { "text" => "null" }]],
      "encodings of replies" => [[search({}), search({}), search({}), search({})], [posts(POST).merge("chunked" => true), posts(POST).merge("gzip" => true), posts(POST.merge("body_md" => LONG)).merge("chunked" => true, "gzip" => true), posts(POST.merge("body_md" => LONG)).merge("chunked" => true)]],
      "connection closed" => [[search({}), create(NEW), search({})], [{ "hang_up" => true }, { "hang_up" => true }, { "hang_up" => true }]]
    }
  end
end
