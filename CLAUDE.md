# Working rules for Claude

Project goal and dependency rules: @README.md
Build order: @docs/build-order.md
Reference docs: see @.claude/rules/docs.md

## What a unit is
One Swift file in core/, adapters/ or addons/ = one unit = one spec at
docs/specs/<Module>/<Name>.md. The spec name must match the file name.
<Module> is a sub-folder of the Swift package inside core/, adapters/ or
addons/ (Models means .../Sources/<Package>/Models/). The spec names the
exact file path.

tools/ holds standalone tools such as the step 0 Recorder (decision 0005).
They are exempt from the spec lifecycle, use nothing from core/ or
adapters/, and nothing outside tools/ imports them.

## Lifecycle for every unit
1. Explore. The user runs experiments in ml/experiments. You answer
   questions and plot what you're asked. Don't propose an algorithm unless
   asked.
2. Spec. The user decides every input, output and behavior. Copy
   docs/specs/_template.md, interview the user one section at a time, and
   write down their answers. List gaps as questions. Never fill a gap with
   your own guess.
3. Approve. Only the user sets `status: approved`. Approved specs are frozen.
4. Implement. Tests first, from the spec's examples. Then the smallest code
   that passes. Nothing the spec doesn't ask for: no extra parameters,
   options, logging or helpers.
5. Verify. Run the tests, then hand off to the code-reviewer agent and save
   its findings (see Keep a record).
6. Explain-back. The user explains the code to you. Ask questions until
   every line is covered. The unit is done only when the user says so.

## Hard rules
- Work on one unit at a time. Don't touch files outside it.
- Never create or edit project files through the shell. Use the file tools
  so the hooks can check them.
- If a spec is unclear or seems wrong, stop and ask. Don't work around it.
- A change to structure, data contracts or dependencies needs a decision
  record in docs/decisions/. Ask the user before writing one.
- Plain English. Short answers.

## Shippable items (apps/Tracker)
shippable_items/ tracks what stands between the Tracker and the App Store:
findings.md (problems and their status) and app-store-checklist.md
(checkpoints for every release).
- Before any new feature or change to the Tracker, even a minor one, read
  findings.md. Tell the user which "Must fix" items are still open and ask
  whether to fix those first.
- After the change, update both files: new problems found, items fixed (with
  commit and date), new things to check.
- Only the user accepts shipping with an open item.
- Never submit to the App Store until every box in app-store-checklist.md is
  ticked for that build and the user says yes.
- What affects shipping the Tracker goes here. Other open questions stay in
  docs/notes/parked.md.

## Keep a record
- Agents can't write files. After a spec-reviewer or code-reviewer run, you
  save its full reply to docs/notes/YYYY-MM-DD-<spec-review|code-review>-<unit>.md,
  e.g. 2026-11-09-spec-review-sample.md. Dated, never overwritten.
- After a docs-sync run, save its findings to docs/notes/docs-sync.md
  (overwritten each run).
- "The newest note" means the newest YYYY-MM-DD note that is not a review
  file. Review files, docs-sync.md and parked.md never count.
- docs/notes/parked.md is the one parked list: open items that don't block
  recording or the benchmark. Work only on what isn't parked.
- Before you finish a session, save a short summary to memory: what was
  done, what was decided, what is still open. Add a pointer in MEMORY.md.
- At session start, read MEMORY.md and the newest note.

## Docs sync
When the docs_sync hook lists changed docs, at session start or before
you finish a turn:
1. Use the docs-sync agent on the listed files.
2. Apply only its safe fixes. This is the one exception to working on one
   unit at a time.
3. Ask the user every question it raises (at most 5 per run, only
   contradictions and blockers). Never edit approved specs.
4. Add unanswered questions and its "for the parked list" lines to
   docs/notes/parked.md, the one parked list. Don't add them to dated notes.
5. Run `python3 .claude/hooks/docs_sync.py mark-synced`.

## Enforced by hooks (.claude/hooks/)
- require_approved_spec: no Swift in Sources/ or Tests/ without an
  approved spec.
- check_core_imports: core/ imports only Foundation (plus test frameworks).
- protect_specs: approved specs can't be edited, and only the user approves.
- guard_shell_writes: blocks shell commands that write to specs or code.
- docs_sync: at session start and before you finish a turn, lists docs and
  rules changed since the last sync.
