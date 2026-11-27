#!/bin/sh
# SessionStart: say once a day when the convexent CLI or this plugin is behind
# the published version. Never blocks a session and never fails it.

CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/convexent-plugin"
STAMP="$CACHE_DIR/last-check"
PLUGIN_JSON="${CLAUDE_PLUGIN_ROOT:-$(dirname "$0")/..}/.claude-plugin/plugin.json"
PLUGIN_URL="https://raw.githubusercontent.com/convexent/convexent-claude-plugin/main/.claude-plugin/plugin.json"
CLI_URL="https://registry.npmjs.org/convexent/latest"

# At most once a day.
mkdir -p "$CACHE_DIR" 2>/dev/null || exit 0
if [ -f "$STAMP" ] && [ -z "$(find "$STAMP" -mmin +1440 2>/dev/null)" ]; then
  exit 0
fi
touch "$STAMP" 2>/dev/null

version_of() { sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([0-9][0-9.]*\)".*/\1/p' | head -1; }
# True when $1 is an older version than $2.
older() { [ "$1" != "$2" ] && [ "$(printf '%s\n%s\n' "$1" "$2" | sort -t. -k1,1n -k2,2n -k3,3n | head -1)" = "$1" ]; }

notes=""

cli_have=$(convexent --version 2>/dev/null | head -1 | tr -d '[:space:]')
cli_latest=$(curl -fsS --max-time 3 "$CLI_URL" 2>/dev/null | version_of)
if [ -n "$cli_have" ] && [ -n "$cli_latest" ] && older "$cli_have" "$cli_latest"; then
  notes="convexent CLI $cli_have is installed; $cli_latest is out (npm install -g convexent@latest)."
fi

plugin_have=$(version_of < "$PLUGIN_JSON" 2>/dev/null)
plugin_latest=$(curl -fsS --max-time 3 "$PLUGIN_URL" 2>/dev/null | version_of)
if [ -n "$plugin_have" ] && [ -n "$plugin_latest" ] && older "$plugin_have" "$plugin_latest"; then
  notes="${notes:+$notes }Convexent plugin $plugin_have is installed; $plugin_latest is out (claude plugin marketplace update convexent && claude plugin update convexent@convexent, then restart)."
fi

[ -z "$notes" ] && exit 0
# Shown to the person, and given to Claude as context.
esc=$(printf '%s' "$notes" | sed 's/\\/\\\\/g; s/"/\\"/g')
printf '{"systemMessage":"%s","hookSpecificOutput":{"hookEventName":"SessionStart","additionalContext":"%s"}}\n' "$esc" "$esc"
exit 0
