require "json"

# MCP の client が送る message と、esa の応答の部品。
module Messages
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
end
