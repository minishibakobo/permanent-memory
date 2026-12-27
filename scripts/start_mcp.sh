#!/bin/bash
ESA_ACCESS_TOKEN=$(/usr/bin/security find-generic-password -s 'esa-mcp-token' -w 2>/dev/null)
if [ -z "$ESA_ACCESS_TOKEN" ]; then
  echo "ERROR: esa-mcp-token not found in Keychain" >&2
  exit 1
fi
export ESA_ACCESS_TOKEN
cd "$(dirname "$0")/.."
if [ ! -x .picoruby/bin/ruby ]; then
  echo "ERROR: PicoRuby is not built. Run: bundle install && bundle exec rake runtime" >&2
  exit 1
fi
exec .picoruby/bin/ruby scripts/mcp_server.rb
