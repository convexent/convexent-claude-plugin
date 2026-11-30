---
name: convexent
description: >
  Build, edit, check and read Convexent financial models (ConvexBooks) with the
  `convexent` CLI: sign in, fetch a model's spec, edit it as JSON, validate,
  save, calculate, run the model's tests, export to Excel, publish snapshots,
  read and add to the organization's account memory, and mark a plan of record.
  Use whenever the user mentions Convexent, a Convexent model or model id, a
  forecast/operating model/scenario they keep in Convexent, or asks to change
  assumptions, metrics, scenarios or actuals in one.
---

# Convexent CLI

The `convexent` CLI is a thin HTTP client for the Convexent API. Calculation,
validation, Excel generation and AI work all happen on the server, so the CLI
needs the binary on PATH **and** network access to `api.convexent.com`.

Written for CLI **0.8.0**. If `convexent --version` prints something older,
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
convexent memory show                                 # 0. what this account has already learned (§4a)
SNAP=$(convexent model get $ID --output json | jq -r .snapshot_id)  # the snapshot you're editing
convexent model get $ID --full-json > spec.json       # 1. the whole spec (also prints "snapshot <id>" on stderr)
#  2. edit spec.json in a script, finding nodes by `id` (never by array position)
convexent model validate $ID --spec spec.json         # 3. must report 0 validator failures
convexent model diff $ID --spec spec.json             # 4. only the changes you meant
convexent model calculate $ID --spec spec.json --metrics revenue,cash  # 5. check the numbers before saving (§8)
convexent model save $ID --spec spec.json --base $SNAP -m "<why>"  # 6. full-spec replace; read the receipt
convexent model test $ID                              # 7. the model's own tests; exit 1 = a test failed
convexent memory append --section Lessons "<what you learned>"     # 8. only if you learned something the next agent needs
```

- `--spec -` reads the spec from stdin on `validate`, `save` and `model create`.
- `get --full-json` prints exactly what `save --spec` accepts, so the round
  trip is clean.
- **Take the base from `model get`.** `snapshot_id` is the model's newest
  save (create, update or restore). Don't take the newest `model audit` entry:
  History also lists reads, and a read is not a base.
- **Validate before every save.** `validate` exits 6 on a broken spec and lists
  each failure in `validator_results` (`name`, `severity`, `message`). Its
  `warning_findings` has one item per warning (`code`, `message`, `node_ids`,
  `suggested_fix`); on an older server only the prose `warnings` come back.
  Warnings don't block a save. Judge whether your edit caused one, and say so.
- **Calculate the draft before saving.** `calculate --spec` runs the unsaved
  spec and never writes it. `--metrics a,b` returns just those metrics (unknown
  ids exit 6), which keeps the output small.
- **Every save needs `--base` and `-m`.** `--base` is the snapshot your edit
  started from; `-m` says why, in a sentence a person reading the model's
  History will understand ("Q4 reforecast: churn 3% → 2.5% per Kim's 11/28
  email"). Without either, the CLI refuses before sending anything (exit 2).
  If someone saved after your base, the save is refused with exit 8, names who
  saved and their message, and writes nothing. Get the model again, redo your
  edit on the new spec, and save with the new base. Never retry the same file.
- **Read the save receipt.** `save` runs the same checks as `validate` and
  refuses a failing spec (exit 6). Its output gives:
  - `save.snapshot_id`: the `--base` for your next save.
  - `save.change_count`, and `changed: false` when nothing changed.
  - `save.pruned`: assumptions or metrics the save removed because nothing
    referenced them. If one was meant to stay, re-add it and save again.
  - `server_changes`: everything the server changed in what you sent (text
    output: "The server changed N things in what you sent:", one path per
    line). What is stored is the receipt's version, not your file: get the
    model again before your next edit, and say so if a change matters.
  - `validation_warnings`.

  If the output has `notes`, the server is older than the CLI. Act on what
  they say (for example, run `validate` yourself when the full checks didn't
  run).
- **Run `model test` after a structural change** when the model has tests
  (`models[0].tests`). Report a failing test to the user even if it failed before
  your edit; say which.

Undo, as a last resort:

```bash
convexent model audit $ID                           # change history, newest first, with each save's message
convexent model audit $ID --snapshot <audit-id>     # the full spec as it was then
SNAP=$(convexent model get $ID --output json | jq -r .snapshot_id)
convexent model restore $ID --snapshot <audit-id> --base $SNAP -m "<why>"   # roll back to it
```

Don't use `model patch` or `model edit propose/apply`. `patch` is index-based
JSON Patch and has silently half-applied edits when array positions shifted;
AI edit is redundant when you are writing the spec yourself. Both are being
retired.

## 4a. Account memory

Each organization has one **account memory**: a markdown document with five
headings (About, Models, Lessons, Workarounds, To-dos) that people edit in
the app and agents edit with the CLI. It is where what an agent learns about
the account goes, so the next session starts from it.

```bash
convexent memory show                      # read it first, every session (--section Lessons for one part)
convexent memory append --section Lessons "Annual-suffixed assumptions are stored annually; use bare ids for monthly costs"
convexent memory append --section To-dos "Recalibrate trial-to-paid after the December close"
convexent memory history                   # who saved what, and why
```

- `append` adds a paragraph to the end of one section and retries by itself
  if someone saved in between. Its default message is `append: <text>`; give
  `-m` when the reason isn't obvious from the text.
- To rewrite more than a line: `convexent memory get > memory.md` (stderr
  prints `version <n>`), edit, then
  `convexent memory save memory.md --base <n> -m "<why>"`. Exit 8 means
  someone saved since: get it again and redo your edit.
- Keep it short. It is loaded into every session for the account: over about
  5,000 tokens prints a warning, over 10,000 is refused.
- Write what will still be true next month. Don't write a session log or
  anything secret.

**Workarounds.** When you have to work around a gap in Convexent itself (a
bug, a missing feature, behaviour you had to bend around), record it as a
workaround so the product team can see it:

```bash
convexent memory append --workaround "Annual storage rewrite: *_annual ids are stored annually and divided by 12; used bare ids instead"
convexent memory confirm W-3               # still needed today (updates its Confirmed: date)
```

Each workaround gets the next id (`W-<n>`) and today's `Written:` and
`Confirmed:` dates. Tell the user about each one you add. When you come across
an existing workaround that is still needed, `confirm` it.

Send a workaround to Convexent so the product team sees it, once the user
agrees (the entry's text leaves the organization):

```bash
convexent memory share W-3                 # exit 2 "… an owner or admin can turn sharing on" if the org hasn't opted in
convexent memory unshare W-3               # withdraw it
convexent known-issues list                # the product gaps Convexent tracks (only for orgs that share)
```

`memory show` then prints each shared workaround's status, such as
`W-3 … Fixed in 0.8.0: still needed?`. When a workaround reads "still
needed?", check whether the fix removes the need. If it does, take the
workaround out of the memory (`memory get` → edit → `memory save`); if not,
`confirm` it. Only an owner or admin turns sharing on or off
(`convexent memory sharing on|off`, or Settings in the app); turning it off
withdraws everything sent. Don't do it without the user asking.

## 4b. Plan of record

The **plan of record** is the snapshot (named version) reports budget
against. It can be a snapshot of any active model in the organization; the
app calls the main model the **Latest View**.

```bash
convexent model plan-of-record show                          # what is designated, from which model, and the last change
convexent model plan-of-record mark --label "FY2027 plan of record" --model <plan-model-id> --yes
convexent model plan-of-record mark --copy <snapshot-id> --yes   # designate an existing snapshot
convexent model plan-of-record history                       # every change, who made it, and the snapshot before
```

- **Confirm with a person before `mark` or `clear`.** Name the model, the
  snapshot and its label, and wait for a yes. `--yes` records that you did;
  the CLI needs it when it is not run at a terminal.
- `mark --label` takes a new snapshot of the model now (the Latest View
  unless `--model`) and designates it. It never changes the model.
- Never edit, save, or sync actuals into a plan-of-record model. A plan is a
  frozen budget.
- To undo a wrong designation: `history` shows the snapshot it replaced;
  `mark --copy <that id> --yes`, or `clear --yes` if there was none.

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
| 4 | not found (also: no such workaround, or it isn't shared) | check the id and the org (see below) |
| 5 | permission denied | check `auth status` shows the right org |
| 6 | invalid input / spec | fix what `validator_results` names |
| 7 | job failed | `convexent job get <job-id>` |
| 2 | a required flag is missing (`save`/`restore` without `--base` or `-m`, `plan-of-record mark` without `--yes` off a terminal), or the org doesn't share workarounds yet | add what the message names |
| 8 | someone saved after your base (`model save`/`restore --base`, `memory save --base`) | get it again, redo the edit, save with the new base |

"No ConvexBook matches the given query." means the model doesn't exist **or
belongs to a different org** than the one you're signed in to. Some commands
exit 1 for it rather than 4. Check `auth status` (and the profile or
`CONVEXENT_CONFIG_DIR` you're using) first.

When something breaks, before asking the user: `convexent --version` →
`convexent auth status` → `convexent project list` (can you read at all?) →
the exit code. Then ask, with the failing command and its full stderr.

All commands print JSON when piped; use `--output text` or `--output table`
for people.
