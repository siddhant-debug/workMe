# Build order

Pass bars are starting targets, adjust.

Watch sensors only until step 7. AirPods come in there, as an optional add-on. The iPhone app is a courier: it receives files and passes them to the Mac. It records nothing.

0. Data contracts (Sample, MotionRecording, SetLabel) + Recorder app, watch sensors only. Pass: one session recorded on the watch and readable on the Mac. **Done** (the user, 17 Nov 2026): recording passes, with 100 % coverage at 199.6 Hz since build 5. Only Sample has a spec; MotionRecording and SetLabel specs are parked (docs/notes/parked.md).
1. Replay adapter + labeled sessions. Pass: 2 weeks of labeled PPL sessions replay through core.
2. SetDetection. Pass: finds start/end of >=95% of sets.
3. RepCounting. Pass: within ±1 rep on >=95% of sets. Takes the exercise as an input (decision 0012, proposed).
   Interim target (the user, 17 Nov 2026): within ±1 rep on >=80% of exact-truth sets (reps written down right after each set, `.claude/plans/rep-truth.md`) of lat pull down, rows, curls (barbell or Smith), shrugs and rear delts, all with both arms. Memory-logged sets don't count toward it. Scored by `ml/experiments/benchmark.py`; a change is kept only if that pooled score rises. Presses, one-arm, alternating, hands-fixed and leg exercises are deferred. 95 % stays the final goal.
4. ExerciseClassification with plan prior. Pass: correct on >=90% of first sets; asks the user when unsure.
5. WeightResolution. Pass: correct carry-forward across sessions.
6. Minimal UI (use the design-system skill at this step).
7. Add-ons: Voice, AirPods fusion, Coach. (Recording AirPods head motion early, decision 0011, is parked since 17 Nov 2026.)
