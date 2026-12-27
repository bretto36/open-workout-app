# Open Workout for iPhone

Import a training plan written by an AI chat, do its workouts, and let what you lifted shape the next session. Works offline, with no account. Plans use the [Open Workout format](https://github.com/bretto36/open-workout).

**Status: first version in progress.** See [the plan and what is left](docs/status.md).

## Run it

You need a Mac with Xcode 16 or later. Open `OpenWorkout.xcodeproj`, choose an iPhone simulator and press Run. To use your own iPhone, choose your team under **Signing & Capabilities** first.

To try it, import [an example plan](OpenWorkoutKit/Tests/OpenWorkoutKitTests/Fixtures/bundles-hybrid-base-4wk.json).

## How it fits together

| Folder | What it holds |
|---|---|
| `engine/` | The format's validator and the progression rules, bundled into one script |
| `OpenWorkoutKit/` | Everything the app decides: importing, plan order, the workout player's logic, logs. No screens |
| `App/` | Screens, storage and notifications |
| `UITests/` | Tests that import a plan, train, close the app, resume and check week 2, then run timed workouts |

The app runs `engine.js` in JavaScriptCore, so a file gets the same answer here as in the format repo.

## Test

```bash
cd engine && npm ci && npm test
```

```bash
cd OpenWorkoutKit && swift test
```

`npm run test:jsc` in `engine/` runs the validator cases in WebKit's JavaScriptCore on Linux. It needs the `jsc` command, from the `libjavascriptcoregtk-bin` package. `swift test` also works on Linux, but skips the tests that need Apple's JavaScriptCore.

## Update the format

Change the `open-workout` commit in `engine/package.json`, then:

```bash
cd engine && npm install && npm run build && node test/parity-cases.mjs && npm test
```

If `formatVersion` changed, also update `supportedVersion` in `Importing.swift` and `formatVersion` in `Log.swift`.
