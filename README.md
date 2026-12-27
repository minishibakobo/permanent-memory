# permanent-memory

MCP server on [PicoRuby](https://github.com/picoruby/picoruby) that provides esa-backed permanent memory for Claude Desktop and Claude Code.

## What it does

Exposes three MCP tools backed by esa.io so Claude can search, create, and update persistent memory posts:

| Tool | Description |
|---|---|
| `permanent_memory_search` | Search posts tagged `永続` (excluding Archived) |
| `permanent_memory_create` | Create a new permanent memory post |
| `permanent_memory_update` | Update an existing post (with conflict detection) |

Claude Code users also get three skills:

- `/permanent-memory-setup` — Initial setup (dependencies, Keychain token, Claude Desktop config)
- `/permanent-memory-archive` — Archive a post (remove from active memory)
- `/permanent-memory-organize` — Review and clean up all permanent memory posts

**Backend**: esa.io `bist` team, posts tagged `永続`

## Setup

Open this repository in Claude Code and run:

```
/permanent-memory-setup
```

The skill guides you through dependency installation, esa API token registration in macOS Keychain, and Claude Desktop configuration.

> **Authentication note:** `scripts/start_mcp.sh` reads `esa-mcp-token` from the macOS Keychain at startup. No secrets are stored in code or config files.

## Project structure

```
lib/mcp.rb          # MCP over stdio for PicoRuby, written like the mcp gem (nothing about esa in it)
scripts/
  mcp_server.rb     # MCP tool definitions (search / create / update)
  start_mcp.sh      # Keychain auth + server launcher
test/               # Compares the server with the recorded replies of the CRuby version
Gemfile, Rakefile   # For CRuby 4.1.0, which builds PicoRuby and runs the tests
```

## Development

CRuby 4.1.0 builds PicoRuby and runs the tests. The server itself runs on the PicoRuby in `.picoruby` and uses no gems.

```sh
bundle install
bundle exec rake runtime   # builds PicoRuby into .picoruby
bundle exec rake           # builds it when needed, then runs the tests
```

The tests start the server as it is and answer for `api.esa.io` with `test/support/fake_esa.rb`, a local HTTPS proxy with its own certificate. No esa token is needed. `test/golden.json` holds what the CRuby version returned; how it was recorded is in `test/record.rb`.

### Notes for PicoRuby

- `lib/mcp.rb` checks `type`, `properties`, `items` and `required` of an input schema. Any other keyword that restricts a value, such as `enum`, raises an `ArgumentError` when the tool is defined.
- PicoRuby leaves SIGTERM and SIGINT unhandled while `$stdin.gets` waits, so the server sets both to `SYSTEM_DEFAULT`.
- HTTPS is TLS 1.2. The root certificates are those of `SSL_CERT_FILE`, or of the system (`/etc/ssl/cert.pem` on macOS).
- PicoRuby does not start without `HOME`.
