require "json"

# MCP の client が送る行と、esa の応答の組。test/golden.json はこの組に対する応答の記録。
module Cases
  POST = {
    "number" => 12, "name" => "[esa][記憶] 概要", "full_name" => "[esa][記憶] 概要 #永続", "wip" => false,
    "body_md" => "# 見出し\n\n- \"引用\" と \\ と\tタブ\n- 絵文字 🧠\n- </script> & <b>\n", "tags" => %w[永続 ruby],
    "revision_number" => 7, "url" => "https://bist.esa.io/posts/12", "updated_at" => "2026-03-01T12:34:56+09:00",
    "created_by" => { "screen_name" => "creator" }, "updated_by" => { "screen_name" => "updater" }
  }.freeze
  NOT_FOUND = { "error" => "not_found", "message" => "Not found" }.freeze
  LONG = "長い本文 0123456789 🗂\n" * 6_000

  module_function

  def request(method, params = nil, id: 1)
    { "jsonrpc" => "2.0", "id" => id, "method" => method, "params" => params }.compact
  end

  def tool(name, arguments, **rest) = request("tools/call", { "name" => name, "arguments" => arguments }.merge(rest))

  def search(arguments) = tool("permanent_memory_search", arguments)

  def create(arguments) = tool("permanent_memory_create", arguments)

  def update(arguments) = tool("permanent_memory_update", arguments)

  def posts(*list) = { "json" => { "posts" => list, "prev_page" => nil, "next_page" => nil, "total_count" => list.size } }

  NEW = { "title" => "[a][b] 新規", "body_md" => "本文 \"x\"\n🧠" }.freeze
  CHANGE = { "post_number" => 12, "title" => "[a] 更新", "body_md" => "新しい本文" }.freeze

  # 名前 => [送る行, esa の応答]。行は Hash / Array (JSON にする) か String (そのまま送る)。
  def all
    protocol.merge(malformed, arguments, searching, creating, updating, transport)
  end

  def protocol
    initialize_with = ->(version) { request("initialize", { "protocolVersion" => version, "capabilities" => {}, "clientInfo" => { "name" => "test", "version" => "0" } }) }
    {
      "initialize" => [%w[2025-11-25 2025-06-18 2025-03-26 2024-11-05 2099-01-01].map(&initialize_with) << request("initialize") << request("initialize", {})],
      "session" => [[
        initialize_with.("2025-06-18"), { "jsonrpc" => "2.0", "method" => "notifications/initialized" },
        request("tools/list", {}, id: "list-1"), request("ping", id: 2), search({}).merge("id" => 3)
      ], [posts(POST)]],
      "tools/list" => [[request("tools/list"), request("tools/list", { "cursor" => "x" }), request("tools/list", [])]],
      "empty lists" => [%w[prompts/list resources/list resources/templates/list].map { request(it) }],
      "other methods" => [[
        request("resources/read", { "uri" => "x://y" }), request("prompts/get", { "name" => "p" }),
        request("resources/subscribe", { "uri" => "x://y" }), request("resources/unsubscribe", { "uri" => "x://y" }),
        request("completion/complete", {}), request("elicitation/create", {}),
        request("logging/setLevel", { "level" => "info" }), request("logging/setLevel", { "level" => "loud" }), request("logging/setLevel"),
        request("server/discover"), request("notifications/progress", {}), request("notifications/cancelled", {})
      ]],
      "notifications" => [%w[notifications/initialized notifications/cancelled notifications/progress tools/list nothing].map { { "jsonrpc" => "2.0", "method" => it } } << request("ping")]
    }
  end

  def malformed
    {
      "not JSON" => [["{", "", "   ", "nonsense", "{\"a\":1} x", "\"\\ud800\"", request("ping")]],
      "not a request" => [["1", "null", "\"text\"", "{}", "[]", "[{}]"]],
      "ids" => [["abc-1_X", "a b", "", 1.5, true, [], {}, 12_345_678_901_234_567_890, -1, "日本語"].map { request("ping", id: it) } << '{"jsonrpc":"2.0","id":null,"method":"ping"}'],
      "versions and names" => [[
        { "id" => 1, "method" => "ping" }, { "jsonrpc" => "1.0", "id" => 1, "method" => "ping" }, { "jsonrpc" => 2.0, "id" => 1, "method" => "ping" },
        request("rpc.x"), { "jsonrpc" => "2.0", "id" => 1 }, { "jsonrpc" => "2.0", "id" => 1, "method" => 3 }, request("Ping"), request("")
      ]],
      "params" => [[request("ping", "text"), request("ping", 1), request("ping", [1]), request("tools/call"), request("tools/call", []), request("tools/call", {})]],
      "batches" => [[
        [request("ping", id: 1), request("ping", id: 2)], [request("ping")], [request("ping"), { "jsonrpc" => "2.0", "method" => "ping" }],
        [{ "jsonrpc" => "2.0", "method" => "ping" }]
      ]],
      "spaces" => [["  #{JSON.generate(request("ping"))}\t\r", "{\"jsonrpc\" : \"2.0\",\t\"id\":1, \"method\":\"pi\\u006eg\"}", '{"jsonrpc":"2.0","id":1,"id":2,"method":"ping"}']]
    }
  end

  def arguments
    {
      "unknown tool" => [[tool("nothing", {}), tool(nil, {}), tool("Permanent_memory_search", {})]],
      "missing arguments" => [[create({}), create({ "title" => "t" }), create({ "body_md" => "b" }), create(nil), update({}), update({ "post_number" => 1 }), tool("permanent_memory_update", nil, "_meta" => { "progressToken" => 1 })]],
      "wrong types" => [[
        search({ "query" => 1 }), search({ "query" => nil }), search({ "query" => ["a"] }), search({ "query" => { "a" => 1 } }), search({ "query" => true }), search({ "query" => 1.5 }),
        create({ "title" => 1, "body_md" => 2 }), create(NEW.merge("extra_tags" => "x")), create(NEW.merge("extra_tags" => [1, "a", nil])), create(NEW.merge("extra_tags" => nil)),
        update(CHANGE.merge("post_number" => "12")), update(CHANGE.merge("post_number" => 1.5)), update(CHANGE.merge("post_number" => nil, "title" => [], "body_md" => {}))
      ]],
      "arguments that are no object" => [[search([]), search([1]), search("text"), search(1), search(false), create([]), create("title body_md")]],
      "unknown arguments" => [[search({ "limit" => 1 }), search({ "limit" => 1, "page" => 2 }), create(NEW.merge("wip" => true)), update(CHANGE.merge("tags" => []))]]
    }
  end

  def searching
    {
      "search" => [[search({}), search({ "query" => "ruby" }), tool("permanent_memory_search", nil)], [posts(POST, POST.merge("number" => 13, "body_md" => "")), posts(POST), posts]],
      "search queries" => [["  前後の空白 ", " ", "", "a+b&c=d%20#x", "tag:ruby -in:Archived \"完全 一致\"", "改\n行", "🧠~*.-_"].map { search({ "query" => it }) }, Array.new(7) { posts }],
      "search with _meta" => [[tool("permanent_memory_search", {}, "_meta" => { "progressToken" => "t" })], [posts(POST)]],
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
      "create refused" => [[create(NEW), create(NEW)], [{ "status" => 400, "json" => { "error" => "bad_request", "message" => "不正なリクエスト" } }, { "json" => {} }]]
    }
  end

  def updating
    {
      "update" => [[update(CHANGE)], [{ "json" => POST }, { "json" => POST.merge("name" => "[a] 更新") }]],
      "update by the creator" => [[update(CHANGE), update(CHANGE)], [
        { "json" => POST.merge("updated_by" => nil, "tags" => ["ruby"]) }, { "json" => POST },
        { "json" => POST.merge("updated_by" => nil, "created_by" => nil, "tags" => nil, "revision_number" => nil, "body_md" => nil) }, { "json" => POST }
      ]],
      "update refused" => [[update(CHANGE), update(CHANGE)], [{ "status" => 404, "json" => NOT_FOUND }, { "json" => POST }, { "status" => 400, "json" => { "error" => "conflict", "message" => "競合" } }]],
      "update numbers" => [[update(CHANGE.merge("post_number" => -1)), update(CHANGE.merge("post_number" => 0)), update(CHANGE.merge("post_number" => 99_999_999_999_999_999_999)), update(CHANGE.merge("post_number" => 12.0))], Array.new(4) { { "status" => 404, "json" => NOT_FOUND } }],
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
