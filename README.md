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
scripts/
  mcp_server.rb     # MCP tool definitions (search / create / update)
  start_mcp.sh      # Keychain auth + server launcher
test/               # Compares the server with the recorded replies of the CRuby version
Gemfile             # The server's gem: mcp, the official MCP Ruby SDK
picoruby/Gemfile    # The tool that builds PicoRuby, at a fixed commit
Rakefile            # Builds .picoruby and runs the tests
```

## Development

CRuby 4.1.0 builds PicoRuby and runs the tests. The server itself runs on the PicoRuby in `.picoruby`, with the unmodified [MCP Ruby SDK](https://github.com/modelcontextprotocol/ruby-sdk).

```sh
rake runtime   # builds PicoRuby into .picoruby and installs the gems there
rake           # does so when needed, then runs the tests
```

The tests start the server as it is and answer for `api.esa.io` with `test/support/fake_esa.rb`, a local HTTPS proxy with its own certificate. No esa token is needed. `test/golden.json` holds what the CRuby version with mcp 0.10.0 returned, and `test/golden_mcp_1.15.json` the conversations that mcp 1.15.0 answers differently, recorded on CRuby. How they were recorded is in `test/record.rb`.

### Notes for PicoRuby

- `.picoruby/bin/bundle` runs on the `ruby` of `PATH`. Call it as `.picoruby/bin/ruby .picoruby/bin/bundle` to install gems for PicoRuby.
- PicoRuby leaves SIGTERM and SIGINT unhandled while `$stdin.gets` waits, so the server sets both to `SYSTEM_DEFAULT`.
- HTTPS is TLS 1.2. The root certificates are those of `SSL_CERT_FILE`, or of the system (`/etc/ssl/cert.pem` on macOS).
- PicoRuby does not start without `HOME`.
