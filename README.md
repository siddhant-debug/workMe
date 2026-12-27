# Workout App

Goal: auto-detect the exercise and count reps, with weight from plan + last session and one-tap corrections.

## Dependency rules
- `core` depends on nothing except Foundation; no Apple device frameworks.
- `adapters` depend on `core`. They are the only code that touches sensors, Core ML, HealthKit or storage.
- `addons` depend on `core` only. The app must work with every addon removed.
- `apps` depend on `core` + `adapters` (addons optional) and contain UI only. Exception: `apps/Tracker` is standalone (decision 0013). It imports nothing from `core` or `adapters`, and nothing imports it.
- `tools` are standalone (decision 0005). They import nothing from `core` or `adapters`, and nothing imports them.
- `ml/experiments` is never imported by anything.

See [docs/build-order.md](docs/build-order.md).
