# Working rules for Claude

Project goal and dependency rules: @README.md
Build order: @docs/build-order.md
Reference docs: see @.claude/rules/docs.md

## What a unit is
One Swift file in core/, adapters/ or addons/ = one unit = one spec at
docs/specs/<Module>/<Name>.md. The spec name must match the file name.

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
5. Verify. Run the tests, then hand off to the code-reviewer agent.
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

## Enforced by hooks (.claude/hooks/)
- require_approved_spec: no Swift in Sources/ or Tests/ without an
  approved spec.
- check_core_imports: core/ imports only Foundation (plus test frameworks).
- protect_specs: approved specs can't be edited, and only the user approves.
- guard_shell_writes: blocks shell commands that write to specs or code.
