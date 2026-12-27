# permanent-memory

PicoRuby で動く MCP server。esa.io `bist` チーム・tag `永続` をバックエンドとする永続記憶。

## Tools

- `permanent_memory_search` — 検索（`tag:永続 -in:Archived`）
- `permanent_memory_create` — 新規作成（タグ `永続` 自動付与）
- `permanent_memory_update` — 更新（revision 競合検知あり）

実装: `scripts/mcp_server.rb`

## Skills（Claude Code のみ）

- `/permanent-memory-archive` — ポストをアーカイブして記憶から除外
- `/permanent-memory-organize` — 永続記憶ポストの整理・重複排除

## Dev

```sh
rake runtime   # CRuby 4.1.0 で PicoRuby と gem を .picoruby に用意する
rake           # 入力が変わっていれば用意し直し、test を並べて回す
```

server は PicoRuby の上で、公式の MCP Ruby SDK (mcp gem) を無改修で使う。`test/golden_*.json` は CRuby で動かした時の応答の記録で、これと同じ物を返す。test は層ごとに分かれている (README.md の Development)。

認証・設定の詳細は README.md 参照。
