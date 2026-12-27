# Data contracts

Names and one-line purpose only. Schemas get defined in step 0.

- Sample: one timestamped sensor reading. Spec: `docs/specs/Models/Sample.md`.
- MotionRecording: one recording session from one device: its header (formatVersion, device, wrist, crown side, clock reference, motion API, measured sample rate), its samples and its set labels, all held in memory. Storage splits them into files.
- Head motion (not a contract yet): the Recorder also writes headphones.csv, AirPods head motion on the watch's clock (decision 0011, approved). Whether it becomes part of MotionRecording or a new contract is open (12 Nov note, item 36).
- SetLabel: one set's ground truth, start and end marked by the user on the watch with a pinch (decision 0010; older sessions: found on the Mac), exercise and reps entered from plan.txt on the Mac after the session. No weight.
- SetRecord: one logged set (exercise, weight, reps, confidence, source). The app's own guess, not ground truth. Not used in step 0.

Decisions for Sample, MotionRecording and SetLabel: `docs/decisions/0001-step-0-data-contracts.md` (approved). Background: `docs/notes/2026-10-31-design-discussion.md`, section 6.
