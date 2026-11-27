# Convexent Claude Code Plugin

Teaches Claude Code (and, through the build outputs, claude.ai and other agents)
to work with Convexent financial models through the `convexent` CLI.

## What's included

| Part | What it does |
|---|---|
| `skills/convexent/SKILL.md` | The one skill: install, sign in, the main loop (get → validate → save → calculate → test), the spec format, balance-sheet rules, gotchas, exit codes. Loaded automatically when a task involves Convexent. |
| `/convexent:model-create` | Create a model from documents or from a spec |
| `/convexent:model-export` | Download a model as an Excel workbook |
| `hooks/` | At session start, at most once a day, says when the CLI or this plugin is behind the published version |
| `scripts/build.sh` | Builds `dist/convexent-skill.zip` (claude.ai) and `dist/AGENTS.md` (ChatGPT, Codex, others) from the same `SKILL.md` |

Edit `skills/convexent/SKILL.md` only; the other outputs are generated from it.

## Prerequisites

- [Claude Code](https://claude.com/claude-code)
- The CLI: `npm install -g convexent` (0.6.0 or later)
- A Convexent account

In Cowork, add `npm install -g convexent` to the environment's setup script.

## Install

```bash
claude plugin marketplace add https://github.com/convexent/convexent-claude-plugin.git
claude plugin install convexent@convexent
```

Or for everyone on a project, in `.claude/settings.json`:

```json
{
  "enabledPlugins": { "convexent@convexent": true },
  "extraKnownMarketplaces": {
    "convexent": {
      "source": { "source": "git", "url": "https://github.com/convexent/convexent-claude-plugin.git" },
      "autoUpdate": true
    }
  }
}
```

## Keep it up to date

Claude Code doesn't auto-update third-party marketplaces unless you turn it on.
With it on, Claude Code refreshes the marketplace and its installed plugins at
startup. Either:

- run `/plugin`, open **Marketplaces → convexent**, and choose **Enable auto-update**, or
- set `"autoUpdate": true` on the `convexent` entry under `extraKnownMarketplaces`
  in your settings (as above).

To update by hand: `claude plugin marketplace update convexent && claude plugin update convexent@convexent`,
then restart Claude Code. The session-start notice tells you when either the
plugin or the CLI is behind.

## Sign in

```bash
convexent auth login            # a person at a terminal
convexent auth login-start      # an agent: prints a URL and code to approve,
convexent auth login-status --session <id>   # then poll until approved
op read 'op://Vault/Item/credential' | convexent auth set-token --stdin   # automation
```

Never pass an API key as an argument or paste it into a chat. The CLI does not
read `CONVEXENT_API_KEY`. For several orgs, give each its own
`CONVEXENT_CONFIG_DIR`.

## claude.ai and other agents

```bash
sh scripts/build.sh
```

- Upload `dist/convexent-skill.zip` in claude.ai under Settings → Capabilities → Skills.
- Put `dist/AGENTS.md` where your agent reads instructions (for Codex and
  ChatGPT projects, an `AGENTS.md` at the project root).
