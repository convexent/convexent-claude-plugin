#!/bin/sh
# Build the other two outputs from the one source, skills/convexent/SKILL.md:
#   dist/convexent-skill.zip  upload to claude.ai (Settings → Capabilities → Skills)
#   dist/AGENTS.md            for ChatGPT, Codex and other agents that read AGENTS.md
set -eu
cd "$(dirname "$0")/.."
rm -rf dist && mkdir -p dist
(cd skills && zip -qr ../dist/convexent-skill.zip convexent)
version=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' .claude-plugin/plugin.json | head -1)
{
  printf '<!-- Generated from skills/convexent/SKILL.md (plugin %s) by scripts/build.sh. Do not edit. -->\n\n' "$version"
  awk 'NR==1 && /^---$/ {fm=1; next} fm && /^---$/ {fm=0; next} !fm' skills/convexent/SKILL.md
} > dist/AGENTS.md
echo "built dist/convexent-skill.zip and dist/AGENTS.md (plugin $version)"
