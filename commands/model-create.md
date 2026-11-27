---
description: Create a Convexent model from source documents or from a spec
argument-hint: <document path(s) or spec.json> [--name "..."] [--project <id>]
---

# Model Create

Create a new Convexent model. Follow the `convexent` skill for sign-in, the
spec format and the main loop.

## Arguments

- `$ARGUMENTS` — a source document (PDF, Excel or PowerPoint, up to 20 MB), a
  spec JSON file, or a description of the model plus a document. May include
  `--name "..."` and `--project <id>`.
  - `~/Documents/q3-financials.xlsx --name "Q3 target"`
  - `spec.json --name "Kin plan copy"`

## Instructions

1. **Pick the path.**
   - A document → build from it. Ask what kind of model to build if the user
     didn't say; the CLI needs a `--prompt` with documents.
   - A spec JSON file, or the user wants you to write the model → build from a spec.
   - Only a description and no document → there is no prompt-only create. Write
     a spec yourself (see the skill's spec section), validate it, and create from it.

2. **Project.** `--project` defaults to the organization's project. Only list
   projects (`convexent project list`) if the user wants a different one.

3. **Create.**

   ```bash
   # From documents, one step
   convexent model create --documents <path> --prompt "<what to build>" --name "<name>"

   # From documents, inspecting the extraction first
   convexent upload <path>
   convexent extractions --status complete      # find its extraction; `convexent extraction <id>` shows it
   convexent model create --from-extractions <upload-id> --prompt "<what to build>" --name "<name>"

   # From a spec
   convexent model validate new --spec spec.json
   convexent model create --spec spec.json --name "<name>"
   ```

   `--documents` and `--from-extractions` can't be combined; `--spec` can't be
   combined with either or with `--prompt`, and needs `--name`. Builds from
   documents are async; the CLI waits unless `--no-wait` is given.

4. **Check it.** `convexent model calculate <id>`, then `convexent model test <id>`
   if the model has tests.

5. **Report** the model id, name and project, and what the user can do next:
   change it with the main loop, export it (`/convexent:model-export`), or ask
   questions about it.
