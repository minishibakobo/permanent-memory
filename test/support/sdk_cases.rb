require_relative "messages"

# mcp gem の振る舞い。PicoRuby でも CRuby と同じかを見る。gem の中身の正しさは gem の test に任せる。
# 名前 => [送る行, esa の応答]
module SdkCases
  extend Messages
  include Messages

  module_function

  def all
    {
      "handshake" => [handshake],
      "methods" => [methods_of_mcp],
      "malformed lines" => [malformed],
      "arguments of tools" => [arguments, [posts(POST), posts, posts]]
    }
  end

  def handshake
    with = ->(version) { request("initialize", { "protocolVersion" => version, "capabilities" => {}, "clientInfo" => { "name" => "test", "version" => "0" } }) }
    [request("initialize"), request("initialize", {}), with.("2099-01-01"), with.("2025-06-18")]
  end

  def methods_of_mcp
    [
      *%w[prompts/list resources/list resources/templates/list].map { request(it) },
      request("tools/list", { "cursor" => "x" }), request("tools/list", []),
      request("resources/read", { "uri" => "x://y" }), request("prompts/get", { "name" => "p" }),
      request("resources/subscribe", { "uri" => "x://y" }), request("resources/unsubscribe", { "uri" => "x://y" }),
      request("completion/complete", {}), request("elicitation/create", {}),
      request("logging/setLevel", { "level" => "info" }), request("logging/setLevel", { "level" => "loud" }), request("logging/setLevel"),
      request("notifications/progress", {}), request("notifications/cancelled", {}),
      *%w[notifications/initialized notifications/cancelled notifications/progress tools/list nothing].map { { "jsonrpc" => "2.0", "method" => it } },
      request("Ping"), request(""), request("server/discover"), request("ping")
    ]
  end

  def malformed
    [
      "{", "", "   ", "nonsense", "{\"a\":1} x", "\"\\ud800\"", "\xFF\xFE", "{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"\xFF\"}",
      "1", "null", "\"text\"", "{}", "[]", "[{}]", [1, request("ping")],
      *["abc-1_X", "a b", "", 1.5, true, [], {}, 12_345_678_901_234_567_890, -1, "日本語"].map { request("ping", id: it) }, '{"jsonrpc":"2.0","id":null,"method":"ping"}',
      { "id" => 1, "method" => "ping" }, { "jsonrpc" => "1.0", "id" => 1, "method" => "ping" }, { "jsonrpc" => 2.0, "id" => 1, "method" => "ping" },
      request("rpc.x"), { "jsonrpc" => "2.0", "id" => 1 }, { "jsonrpc" => "2.0", "id" => 1, "method" => 3 },
      request("ping", "text"), request("ping", 1), request("ping", [1]), request("tools/call"), request("tools/call", []), request("tools/call", {}),
      [request("ping", id: 1), request("ping", id: 2)], [request("ping")], [request("ping"), { "jsonrpc" => "2.0", "method" => "ping" }], [{ "jsonrpc" => "2.0", "method" => "ping" }],
      "  #{JSON.generate(request("ping"))}\t\r", "{\"jsonrpc\" : \"2.0\",\t\"id\":1, \"method\":\"pi\\u006eg\"}", '{"jsonrpc":"2.0","id":1,"id":2,"method":"ping"}',
      request("ping")
    ]
  end

  def arguments
    [
      tool("permanent_memory_search", {}, "_meta" => { "progressToken" => "t" }), search({ "limit" => 1 }), search({ "limit" => 1, "page" => 2 }),
      create(NEW.merge("wip" => true)), update(CHANGE.merge("tags" => [])), update(CHANGE.merge("post_number" => 12.0)),
      tool("nothing", {}), tool(nil, {}), tool("Permanent_memory_search", {}),
      create({}), create({ "title" => "t" }), create({ "body_md" => "b" }), create(nil), update({}), update({ "post_number" => 1 }), tool("permanent_memory_update", nil, "_meta" => { "progressToken" => 1 }),
      search({ "query" => 1 }), search({ "query" => nil }), search({ "query" => ["a"] }), search({ "query" => { "a" => 1 } }), search({ "query" => true }), search({ "query" => 1.5 }),
      create({ "title" => 1, "body_md" => 2 }), create(NEW.merge("extra_tags" => "x")), create(NEW.merge("extra_tags" => [1, "a", nil])), create(NEW.merge("extra_tags" => nil)),
      update(CHANGE.merge("post_number" => "12")), update(CHANGE.merge("post_number" => 1.5)), update(CHANGE.merge("post_number" => nil, "title" => [], "body_md" => {})),
      search([]), search([1]), search("text"), search(1), search(false), create([]), create("title body_md")
    ]
  end
end
