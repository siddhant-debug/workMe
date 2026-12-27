# Tracker

A simple iPhone lift tracker: log sets, see the last session, get an overload target. Flutter, local SQLite, no backend. Standalone (decision 0013): it imports nothing from `core/` or `adapters/`, and nothing imports it. Not part of the recording or benchmark work.

## Screens
- **Today**: week row, streak, volume ring, targets to beat, with a full-width Start workout button at the top of that card. A "Continue" card appears for a session started earlier today and opens it where it stopped. A gear opens Settings. A note asks for a backup when none was made, or the last one is 14+ days old and there are new sessions.
- **Settings**: Backup (status line, Back up now, Export CSV, Restore, Restore from an automatic copy, reminder switch, automatic copy switch) and Workout (rest timer on or off, keep screen on while a workout is open; off by default, `wakelock_plus`, decision 0014). Each exercise in a workout has a one-line note ("seat 4"), saved per exercise and part of backups (table `exercise_notes`, schema 3). See "Backup and restore" below.
- **Splits**: a main plan at the top of the Workout tab, a repeating list of plans and rest days (table `splits`, `split_days`). Several can be saved; Today follows the one marked "Following". The next day comes from past sessions (`lib/logic/split.dart`): each session moves the split to the next day with that plan, so a missed day waits and training another day of the split continues from there. Rest days pass one calendar day each. Today shows the split's days with today's marked, and on a rest day what is next, with a button to start it anyway. With no split, Today suggests the plan trained longest ago.
- **Workout**: plans ("New plan" is above the plan list; build from the catalogue, edit, delete; drag the handle to reorder a plan's exercises; a small search button opens a box that filters the exercise list by name, muscle or equipment; "Add your own exercise", in the same row above the list, makes one with a name, day, equipment and main and helping muscles, each picked from a drop-down, and only the name and a main muscle are required; each exercise names the muscles it works, and a body icon opens a front and back diagram with main and helping muscles, from `lib/data/muscles.dart`; a "Muscle guide" screen shows every muscle, including upper and lower chest, the three triceps heads, the two biceps heads, quads and hamstrings; the diagram is drawn in code, not a photograph) and the workout screen (one exercise per page, set table, weight and reps steppers that stay fixed above Log set, tap the weight to type it, a light vibration when a set is logged, rest and elapsed timers that keep counting while the phone is locked; a double tap on Log set saves one set; "Same as last time" fills the steppers from the last session; the ... menu swaps the exercise for this workout, or for the plan too, before its first set).
- **Progress**: an overview list of every exercise you trained, with tabs All / Push / Pull / Legs (All has a header per group) and the 1W/1M/3M/6M/1Y range (both bars are the same style, width and gaps). A row shows the muscle and estimated 1RM (the number of sets for bodyweight exercises), the best set and its change over the range (in kg, or in reps when the weight is the same). The bottom tab bar turns into one round button (the current tab's icon, bottom left) while any list is scrolled; it is the full bar again at the top of the list or when you tap the button. Tap a row for the exercise's own screen: top-set chart with dates and the next target (it starts at the first session in the range; with one session a line says so), best set, est. 1RM (a dash for bodyweight exercises, which store only the added weight), volume (three boxes of equal size), overload card, and a weekly card (volume, sets or sessions per week, Monday to Sunday; per day for 1W). Exercises not trained in the range are left out and counted in a note. A "Past sessions" card lists every session of the exercise, newest first, whatever the range.
- **Compare** (from History): tap Compare and tick any two sessions. It shows the whole workout (sets, reps, volume), every exercise the two share, and any exercise of one against any exercise of the other, with similar ones suggested first. Sets pair by position. Green is up, coral is down; two different exercises are always grey. Nothing is saved. The logic is in `lib/logic/compare.dart`, the similar groups in `lib/data/similar_exercises.dart`.
- **History**: sessions by week, filters, edit a session (change weight and reps, tap the weight to type it, add a set, add an exercise, delete a set after a question; saved at once), or delete it. Exercise names wrap instead of being cut off. A session can only be continued from the Today tab. Finishing a workout (Back or Finish) asks first; a continued session keeps its start time and its sets, and the timer restarts at 00:00. The minutes shown leave out pauses longer than 60 minutes. The app icon is drawn by `tool/make_icon.py`.
- On iPhone the app is portrait only.

## Backup and restore
- The data is one file, `tracker.sqlite`, in the app's Documents folder. iCloud Backup of the whole phone includes it, when the user has that on.
- Back up now writes a copy (`tracker-backup-YYYY-MM-DD.sqlite`) and opens the share sheet. Only a completed action in the sheet counts as a backup (the date and session count are stored); closing the sheet does not. The app cannot check where the file went.
- Automatic copy (switch in Settings, on by default): when a workout is finished, the app saves `auto-backups/auto-YYYY-MM-DD.sqlite` in Documents (one per day, the last 7 kept). A failure never blocks finishing. It does not count as a backup in the status line, because it stays on the phone (iCloud Backup of the phone carries it). "Restore from an automatic copy" lists them, and also "Before the last restore" (`before-restore.sqlite`), which undoes a restore. Deleting the app deletes them.
- Export CSV writes every set (`date,time,plan,exercise,set,weight_kg,reps`). It is not a backup.
- Restore reads a backup file, checks it, keeps a copy of the current data as `before-restore.sqlite` in Documents, then replaces plans, sessions, sets, exercises, exercise notes and splits in one step. A bad file changes nothing. Settings of the phone (rest timer, reminder, last backup) are kept. A backup from an older build is upgraded.
- Reinstalling the app deletes the Documents folder (iOS). Only a backup file or iCloud Backup brings the data back.
- The database is schema version 4 (build 1 was version 1). Version 4 adds the two split tables, which are part of backups. Version 2 added the settings table and the own-exercise columns; version 3 adds the exercise notes table. Upgrades keep all rows.

## Rules
- Overload: 3 x 10 at a weight, then one step up and restart at 8 reps (range 8 to 10). The step is 5 kg for Cable and Machine exercises and 2.5 kg for the rest (decision 0014); the weight buttons use the same step.
- Weekly goal 5 sessions. Weeks start on Monday.
- kg only. Bodyweight exercises log extra weight (0 shows as BW and adds no volume).

## Run
- Phone: `flutter devices`, then `flutter run -d <device-id>`.
- Simulator: `flutter run -d <simulator-id>`.
- Unit and widget tests: `flutter test`.
- Taps through the real app (uses the real database, run on a simulator only): `flutter test integration_test/app_test.dart -d <simulator-id>`.
- After changing tables: `dart run build_runner build --delete-conflicting-outputs`.

## Layout
- `lib/logic/`: pure Dart rules (suggestion, stats, format). Tested first.
- `lib/db/`, `lib/state/`: Drift database and Riverpod providers.
- `lib/ui/`: screens and widgets.
- `lib/data/exercise_catalogue.dart`: the exercise catalogue.
- `lib/data/muscles.dart`: main and helping muscles per exercise. `lib/ui/muscle_views.dart` and `lib/ui/widgets/body_diagram.dart`: the muscle sheet, the Muscle guide and the drawn body figure.
- `lib/logic/backup.dart`: backup status, CSV and file names. `lib/data/auto_backup.dart`: the automatic copy (save after a finished workout, keep the last 7, list for restore). `lib/data/file_tools.dart`: the share sheet and file picker (`share_plus`, `file_selector`), replaced by a fake in tests. `lib/ui/settings_screen.dart`, `lib/ui/custom_exercise_screen.dart`: Settings and the own-exercise form.
- `tool/make_icon.py`: draws the app icon.
- `integration_test/`: run on a simulator only, both use the real database. `app_test.dart` taps through the real app; `seed_ppl_test.dart` makes Push, Pull and Legs plans, logs one session of each and leaves them there.

Open questions are in `docs/notes/parked.md` under "Tracker app".
