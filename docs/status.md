# First version: status

The goal: take a bundle written by an AI chat, import it, train for a full week, and see week 2 targets that reflect what was lifted.

| Stage | State |
|---|---|
| 1. Prove the validator | **Done.** Matches Node on every example and a set of broken files, in Apple's JavaScriptCore |
| 2. Import and view | **Works in the simulator**, including after a restart |
| 3. Strength player | **Works in the simulator**: `strength-a`, closing the app halfway and resuming |
| 4. Progressions | **Works in the simulator**: finishing week 1 raises week 2's squat to 62.5 kg |
| 5. Cardio and conditioning | EMOM, AMRAP and intervals work in the simulator. Timers on a locked phone still need checking on a real one |
| 6. Polish and test | Not started. Needs a phone, large text, VoiceOver, an app icon and a real week of training |

Every push runs these checks on a Mac.

## Choices made along the way

Each of these can be changed.

- **Progression rules live here for now**, in `engine/src/progressions.js`. The plan puts them in the format repo. The file depends on nothing in this app, so it can move there as it is.
- **Units.** Weights are saved in the unit entered and converted only to show them or to apply a progression.
- **Rounding.** Barbell targets round to 2.5 kg or 5 lb. If a plan adds less than that, they round to a smaller plate so the increase is not lost.
- **A missed target** leaves no weight target for next time, so the weight starts at what was last used.
- **Volume and sets build up** once per session or week that earned them. Loads always build on what was last lifted.
- **"Week completed" counts past weeks only**, so targets do not change partway through a week.
- **Intervals run hands-free.** Rest steps start by themselves, and so does timed cardio that follows on. Strength sets always wait.
- **EMOM results** are saved as one set per interval, from one entry at the end.
- **Two runs of a plan need different start dates** once the first has logs, because the log format tells runs apart by date.
- **Limits on imports:** 1,000 sets in a workout and 24 hours for any timer, so a bad file cannot freeze the app.

## Known gaps

- iOS allows 64 waiting notifications, so an EMOM with more than 60 intervals goes quiet late on if the phone stays locked.
- The format cannot ask for added weight on bodyweight exercises, so those loads do not progress.
