# Apps

Main (the product) has a WatchApp and a PhoneApp. Neither has code yet.
UI only; depends on core + adapters, addons optional.
Never put detection, counting or other logic here.

The step 0 Recorder is not here: it lives in `tools/recorder` (decision 0005). `apps/Recorder` holds only placeholder READMEs.

Exception: Tracker (Flutter lift log, decision 0013) is standalone. It imports nothing from core or adapters, nothing imports it, and it is exempt from the spec lifecycle.
