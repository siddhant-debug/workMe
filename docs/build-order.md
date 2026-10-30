# Build order

Pass bars are starting targets, adjust.

0. Data contracts + Recorder app. Pass: one session recorded from watch and AirPods, time-aligned.
1. Replay adapter + labeled sessions. Pass: 2 weeks of labeled PPL sessions replay through core.
2. SetDetection. Pass: finds start/end of >=95% of sets.
3. RepCounting. Pass: within ±1 rep on >=95% of sets.
4. ExerciseClassification with plan prior. Pass: correct on >=90% of first sets; asks the user when unsure.
5. WeightResolution. Pass: correct carry-forward across sessions.
6. Minimal UI (use the design-system skill at this step).
7. Add-ons: Voice, AirPods fusion, Coach.
