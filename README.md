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
test/               # Tests by layer, see Development
Gemfile             # The server's gem: mcp, the official MCP Ruby SDK
picoruby/
  Gemfile           # The tool that builds PicoRuby, at a fixed commit
  runtime.rb        # Prepares .picoruby when its inputs changed
Rakefile            # Prepares .picoruby and runs the tests
```

## Development

CRuby 4.1.0 builds PicoRuby and runs the tests. The server itself runs on the PicoRuby in `.picoruby`, with the unmodified [MCP Ruby SDK](https://github.com/modelcontextprotocol/ruby-sdk).

```sh
rake runtime   # prepares PicoRuby and the gems in .picoruby
rake           # does so when needed, then runs the static checks and all tests
```

`picoruby/runtime.rb` builds PicoRuby only when its inputs changed: the files in `picoruby/`, the versions of Ruby, the compilers and the libraries, and the environment variables that a compiler reads. It compares their contents, not the times of files. The built binary is kept in `~/.cache/picoruby-mcp-server` under the digest of the inputs, so another clone or server with the same inputs does not build again. With [ccache](https://ccache.dev) on `PATH`, a build after a change compiles only what differs.

| Checks | What they look at |
| --- | --- |
| `test/start_test.rb` | `start_mcp.sh`: the token from the Keychain, the start from any directory |
| `test/server_test.rb` | This server: its tools, the requests to esa, TLS, signals |
| `test/sdk_test.rb` | Whether the SDK behaves on PicoRuby as on CRuby. Whether it is right is left to its own tests |
| `test/runtime_test.rb` | When PicoRuby is built again |
| RuboCop (`Lint` only, no style) | Mistakes in the code that runs on CRuby |
| `mrbc -c` | The syntax of the code that runs on PicoRuby |
| `test/contents_test.rb` | Tokens or personal paths in a file to commit, and Ruby files that neither RuboCop nor `mrbc` looks at |

The server starts as it is, and `test/support/fake_esa.rb`, a local HTTPS proxy with its own certificate, answers for `api.esa.io`. No esa token is needed. The `test/golden_*.json` files hold replies recorded on CRuby, see `test/record.rb`.

### Notes for PicoRuby

- `.picoruby/bin/bundle` runs on the `ruby` of `PATH`. Call it as `.picoruby/bin/ruby .picoruby/bin/bundle` to install gems for PicoRuby.
- PicoRuby leaves SIGTERM and SIGINT unhandled while `$stdin.gets` waits, so the server sets both to `SYSTEM_DEFAULT`.
- HTTPS is TLS 1.2. The root certificates are those of `SSL_CERT_FILE`, or of the system (`/etc/ssl/cert.pem` on macOS).
- PicoRuby does not start without `HOME`.
