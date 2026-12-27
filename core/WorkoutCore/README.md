# WorkoutCore

Swift package (decision 0004): library `WorkoutCore`, test target `WorkoutCoreTests`, no dependencies. Run `swift test` from this folder.

- Models: shared data types.
- SetDetection: finds when a set starts and ends.
- RepCounting: counts reps within a set.
- ExerciseClassification: picks the exercise using the plan as a prior; runs models through an interface, never Core ML directly.
- WeightResolution: carries forward weight from plan and last session.
