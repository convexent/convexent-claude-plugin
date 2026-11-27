---
name: convexent
description: >
  Build, edit, check and read Convexent financial models (ConvexBooks) with the
  `convexent` CLI: sign in, fetch a model's spec, edit it as JSON, validate,
  save, calculate, run the model's tests, export to Excel, publish snapshots.
  Use whenever the user mentions Convexent, a Convexent model or model id, a
  forecast/operating model/scenario they keep in Convexent, or asks to change
  assumptions, metrics, scenarios or actuals in one.
---

# Convexent CLI

The `convexent` CLI is a thin HTTP client for the Convexent API. Calculation,
validation, Excel generation and AI work all happen on the server, so the CLI
needs the binary on PATH **and** network access to `api.convexent.com`.

Written for CLI **0.7.0**. If `convexent --version` prints something older,
upgrade first (`npm install -g convexent@latest`); flags below may not exist.

## 1. Preflight

```bash
convexent --version        # prints a version → continue
convexent auth status      # "authenticated": true → continue; also shows the organization
```

| Result | Meaning | Next |
|---|---|---|
| `command not found` | CLI not installed | §2 Install |
| hangs / network error | sandbox can't reach `api.convexent.com` | tell the user; nothing works until egress is allowed |
| `"authenticated": false` / exit 3 | no token, or it was revoked | §3 Sign in |
| wrong `organization` | signed in to another org | §3 More than one org |

## 2. Install

```bash
npm install -g convexent
```

Where the global prefix isn't writable (Cowork and other sandboxes):

```bash
mkdir -p ~/.npm-global && npm config set prefix ~/.npm-global
npm install -g convexent
export PATH="$HOME/.npm-global/bin:$PATH"   # add to ~/.bashrc so it sticks
```

## 3. Sign in

Use the browser flow. It never exposes a key to the agent.

```bash
# Agents (calls return immediately; good for short per-command timeouts)
convexent auth login-start                       # prints session_id, auth_url, code
#   → show the user the URL and code; they approve in their browser
convexent auth login-status --session <session-id>   # poll every 5–10 s: pending | approved | expired
#   → on "approved" the token is saved to ~/.convexent/credentials.json

# A person at a terminal
convexent auth login                             # opens the browser and waits
```

Automation with a long-lived API key (from app.convexent.com → Settings → API
keys): pipe it in. `set-token` reads only from stdin.

```bash
op read 'op://Vault/Item/credential' | convexent auth set-token --stdin
convexent auth set-url https://staging-api.convexent.com   # only for a non-production host
```

- **Never ask the user to paste a key into the chat**, and never put a key on
  the command line. The transcript is a leak.
- The CLI reads the token only from its config directory. There is **no**
  `--token` flag and **no** `CONVEXENT_API_KEY` variable.

### More than one org

One config directory holds one sign-in. For several orgs, give each its own
directory and select it per command:

```bash
export CONVEXENT_CONFIG_DIR=~/.convexent-acme   # then sign in once in that directory
convexent auth status                           # confirm "organization" before any write
```

Always check `auth status` shows the org you expect before a `save`. A model
id from another org fails as "not found" (see §11).

## 4. The main loop

Every change to a model goes through this loop. Never hand-edit by array index.

```bash
ID=<model-id>
SNAP=$(convexent model audit $ID --output json | jq -r '.[0].id')  # the snapshot you're editing
convexent model get $ID --full-json > spec.json       # 1. the whole spec
#  2. edit spec.json in a script, finding nodes by `id` (never by array position)
convexent model validate $ID --spec spec.json         # 3. must report 0 validator failures
convexent model diff $ID --spec spec.json             # 4. only the changes you meant
convexent model calculate $ID --spec spec.json --metrics revenue,cash  # 5. check the numbers before saving (§8)
convexent model save $ID --spec spec.json --if-snapshot $SNAP  # 6. full-spec replace; read the receipt
convexent model test $ID                              # 7. the model's own tests; exit 1 = a test failed
```

- `--spec -` reads the spec from stdin on `validate`, `save` and `model create`.
- `get --full-json` prints exactly what `save --spec` accepts, so the round
  trip is clean.
- **Validate before every save.** `validate` exits 6 on a broken spec and lists
  each failure in `validator_results` (`name`, `severity`, `message`). Its
  `warning_findings` has one item per warning (`code`, `message`, `node_ids`,
  `suggested_fix`); on an older server only the prose `warnings` come back.
  Warnings don't block a save. Judge whether your edit caused one, and say so.
- **Calculate the draft before saving.** `calculate --spec` runs the unsaved
  spec and never writes it. `--metrics a,b` returns just those metrics (unknown
  ids exit 6), which keeps the output small.
- **Save with `--if-snapshot`.** If someone else saved the model after you read
  it, the save is refused with exit 8 and nothing is written. Read the model
  again, redo your edit on the new spec, and save. Never retry the same file.
- **Read the save receipt.** `save` runs the same checks as `validate` and
  refuses a failing spec (exit 6). Its output gives:
  - `save.snapshot_id`: pass this to `--if-snapshot` on your next save.
  - `save.change_count`, and `changed: false` when nothing changed.
  - `save.pruned`: assumptions or metrics the save removed because nothing
    referenced them. If one was meant to stay, re-add it and save again.
  - `validation_warnings`.

  If the output has `notes`, the server is older than the CLI. The full checks
  didn't run, so run `validate` yourself.
- **Run `model test` after a structural change** when the model has tests
  (`models[0].tests`). Report a failing test to the user even if it failed before
  your edit; say which.

Undo, as a last resort:

```bash
convexent model audit $ID                           # change history, newest first
convexent model audit $ID --snapshot <audit-id>     # the full spec as it was then
convexent model restore $ID --snapshot <audit-id>   # roll back to it
```

Don't use `model patch` or `model edit propose/apply`. `patch` is index-based
JSON Patch and has silently half-applied edits when array positions shifted;
AI edit is redundant when you are writing the spec yourself. Both are being
retired.

## 5. The spec

Top level: `{views, models, supermod_version}`. The model is `models[0]`:
`id, title, dimensions, assumptions, metrics, actuals, tests, display,
metric_layout, assumption_layout, metadata`.

**Dimensions.** `time` (`kind: time`, `calendar: {start, end, freq: monthly}`)
and optional `enum` dimensions (`values: [...]`), such as a scenario.

**Assumptions** (`kind`):

- `scalar`: one `value`.
- `tensor` with `series`: explicit values per coordinate,
  `series: [{coord: {time: "2026-09"}, value: 1000000}]`. Coordinate keys must
  equal the assumption's `dims` exactly, with no missing or extra keys.
- `tensor` with `growth`: `growth: {seed, rates: {"2027": 0.05}}`. Growth needs
  the `time` dimension. Across a non-time dimension it nests by coordinate:
  `growth: {base: {seed, rates}, downside: {seed, rates}}`.
- `tensor.from_table`: values read from a table.

Put the reason for a value in the assumption's `metadata`
(`source`, `rationale`, `evidence`, `sensitivity`, `description`) so the next
person or agent knows why it is what it is.

**Metrics**: `id`, `dims`, `expr`. Expressions support arithmetic,
`IF(cond, a, b)` (nestable), `period_year()`, `period_month()`,
`shift(metric, by=-1, dim=time, seed=X)` and `sum_over(x, by=[...])`. A metric
picks up the dimensions of what it references, so you don't declare a dimension
a dependency brings in.

A per-period input is a series assumption mirrored into a metric by a
one-variable expression, e.g. assumption `safe_proceeds_forecast` (series) →
metric `proceeds_from_safe = safe_proceeds_forecast`.

**Actuals**: `models[0].actuals` is a list of blocks
`{target: <metric id>, dims: ["time"], series: [{coord: {time}, value, source}], metadata}`.
Actuals override a metric's expression for the periods they cover, so changing
a forecast formula never changes history. Actuals stay `dims: ["time"]` even in
a model with scenarios; history is the same in every scenario.

**Tests**: `models[0].tests`, e.g.
`{id: "cash_never_negative", kind: "bound", target: "cash_balance", min: 0}` or
`{kind: "monotone", target: "revenue", direction: "increasing"}`.

## 6. The balance sheet must close

If the model has a balance sheet, it is only useful when `bs_check ≈ 0` in every
period and every scenario, after every change.

- **Cash is the plug**: `ending_cash = shift(ending_cash, seed=initial_cash) + free cash flow + financing`.
- **Each cash-flow `change_in_X` must equal the balance-sheet change in X.** If
  the two use different bases (say inventory on a days-of-inventory basis in the
  balance sheet but a production-cash basis in the cash flow), `bs_check` drifts.
- A cost that hits the P&L but is **capitalized** goes into **both** the
  balance-sheet line (e.g. `inventory`) and its cash-flow change
  (`change_in_inventory`). Miss one and `bs_check` is off by exactly that amount.
- After writing actuals, the forecast's opening balances (`initial_*` seeds)
  must match the last actual month, or the first forecast month jumps. Re-anchor
  each balance-sheet seed to the real closing balance, with retained earnings as
  the balancing figure.

## 7. Gotchas

- **Unused nodes are pruned on save.** If an edit stops referencing an
  assumption, the save drops it, and a later edit that references it again fails
  with "references undefined nodes". Re-add it in the same save.
- **Enum values must match `^[a-z][a-z0-9_]*$`**: lowercase snake_case
  (`"Series A"` → `series_a`). They become Excel defined-name fragments.
- **A missing enum coordinate computes as 0 without an error.** List every
  coordinate for every scenario-varying assumption.
- **`MAX_TENSOR_SIZE` is 1000**: the product of an assumption's dimension sizes.
- **Assumption ids ending in `_annual` are special.** The app stores them as
  annual figures and divides by 12 when calculating, and rewrites a monthly
  value you save back to annual. For a direct monthly cost, use an id without
  the suffix (`legal`, not `legal_annual`).
- **Check `updated_at`, not `audit`, to confirm a save landed**:
  `convexent model get $ID --output json | jq -r .updated_at`.

## 8. Reading results

`calculate --output json` returns `{metrics, views, time_labels,
actuals_period_count, validation_warnings, validation_warnings_omitted, hints}`.

- `time_labels` lists the periods (`"2026-01"`, …). The first
  `actuals_period_count` of them are actuals; the rest are forecast.
- `metrics.<id>.values` is a list aligned to `time_labels`, or, for a metric
  that varies by scenario, `{<scenario>: [...]}` with every scenario included.
  `--scenario <name>` only changes the text output.

```bash
convexent model calculate $ID --output json | jq '.metrics.revenue.values'
convexent model calculate $ID --output json | jq '.metrics.bs_check.values | .. | numbers' | sort -g | sed -n '1p;$p'
```

## 9. Scenarios are a dimension

A scenario is an `enum` dimension on the model, not a `scenarios` block (that is
rejected). Put `base` first; the first value is the default.

```json
{"id": "scenario", "kind": "enum", "title": "Scenario", "values": ["base", "downside", "high"]}
```

A scenario-varying assumption becomes a tensor over `scenario`:

```json
{"id": "cost_scale_factor", "kind": "tensor", "dims": ["scenario"], "unit": "ratio", "dtype": "number",
 "series": [{"coord": {"scenario": "base"}, "value": 0.90},
            {"coord": {"scenario": "downside"}, "value": 1.00},
            {"coord": {"scenario": "high"}, "value": 0.90}]}
```

- Metrics that reference it become scenario-shaped automatically.
- A scenario only moves cash if it changes a cash driver. A cost that washes
  through inventory changes margin, not the cash low point. To move cash, vary
  volume or the cash-timing series. At thin margins more volume can burn more
  cash.
- For per-product flows, use an enum dimension or parallel metrics per product
  summed into the total. The second keeps the balance sheet simpler.
- A separate model copy (rather than a dimension) is right when the two must
  never share edits, such as a frozen budget next to a live forecast.

## 10. Other tasks

```bash
# Find things
convexent project list --search acme
convexent model list --project <project-id>
convexent model get $ID                                  # readable summary

# Create
convexent model create --documents q3.xlsx --prompt "3-statement model" --name "Q3 model"
convexent upload q3.xlsx && convexent model create --from-extractions <upload-id> --prompt "..."
convexent model create --spec spec.json --name "Copy of plan"   # from a spec you wrote

# Export to Excel (all scenarios, live formulas)
convexent model export $ID --out model.xlsx

# Ask the AI a question about a model (read-only analysis)
convexent model analyze run $ID --prompt "What if trial win rate drops to 40%?"
convexent model analyze run $ID --prompt "Now 30%" --thread <thread-id>

# Freeze outputs for a books page to cite as model:<id8>.<pointer>
convexent model publish $ID --pointer plan-2027 --note "November board plan"
convexent model snapshots $ID
convexent model pointer get $ID plan-2027

# Long jobs
convexent job list --status started
convexent job get <job-id>
```

`model create --prompt` needs `--documents` or `--from-extractions`; there is
no prompt-only create. `--documents` and `--from-extractions` can't be combined.

## 11. Exit codes and errors

| Code | Meaning | Do |
|---|---|---|
| 0 | success | |
| 1 | general error | read stderr |
| 3 | not signed in | §3 |
| 4 | not found | check the id and the org (see below) |
| 5 | permission denied | check `auth status` shows the right org |
| 6 | invalid input / spec | fix what `validator_results` names |
| 7 | job failed | `convexent job get <job-id>` |
| 8 | the model changed since you read it (`save --if-snapshot`/`--if-updated-at`) | get it again, redo the edit, save |

"No ConvexBook matches the given query." means the model doesn't exist **or
belongs to a different org** than the one you're signed in to. Some commands
exit 1 for it rather than 4. Check `auth status` (and the profile or
`CONVEXENT_CONFIG_DIR` you're using) first.

When something breaks, before asking the user: `convexent --version` →
`convexent auth status` → `convexent project list` (can you read at all?) →
the exit code. Then ask, with the failing command and its full stderr.

All commands print JSON when piped; use `--output text` or `--output table`
for people.
