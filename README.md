# Late Developer

*Your photos, developed while you were busy.*

Late Developer will go through your library while your phone is charging, pick a few photos you'd forgotten about, and give them a gentle polish. No redrawn faces. No cloud. Your originals stay exactly as they were.

## Where it is now

This first version touches no photos. It is a log that answers one question: how much time does iOS give the app while the phone charges, at a desk or in the car?

It asks for time in three ways and records each one:

| Source | How it starts | Stops after |
| --- | --- | --- |
| Background task | iOS picks a quiet moment on power (`BGProcessingTask`) | 30 minutes |
| Charger automation | An automation in Shortcuts (`LongRunningIntent`) | 30 minutes |
| Background refresh | iOS picks a moment (`BGAppRefreshTask`) | 20 seconds |

Every ten seconds it notes that it is still running, along with battery, power, lock state, heat and audio output. Nothing leaves the phone unless you share the log yourself.

## Put it on your phone

You need Xcode 27 and an iPhone with iOS 27.

1. Open `LateDeveloper.xcodeproj`. Under *Signing & Capabilities*, choose your team.
2. Run it on your iPhone, then press Stop in Xcode and open the app from the Home Screen. A run under the debugger does not behave like a normal one.
3. In Shortcuts, add an automation for *Charger → Is Connected*, set it to *Run Immediately*, and choose *Charger Connected* from Late Developer.
4. Add another for *Is Disconnected* with *Charger Disconnected*.
5. Use the phone as usual for a week. Don't swipe the app away in the app switcher, because iOS then stops waking it.
6. Share the log as CSV with the button in the top corner.

The automations in steps 3 and 4 are optional. Without them you measure only what iOS gives the app by itself, and the log can't show that the phone was charging while iOS left the app alone.

To measure on two phones, install the app on both and share one file from each, because the log stays on its own phone. The file name and the first column show the model, such as `iPhone13,2` for an iPhone 12. Two phones of the same model look alike, so rename the files yourself. In iOS 27, automations sync between phones on the same Apple Account but can arrive switched off, so check them in Shortcuts on both.

## Put it on your Mac

The Mac app is built from the same target as the iPhone app, so a new screen or rule is in both. You need macOS 27. In Xcode, choose *My Mac* and run it.

Dodge sits in the menu bar and carries on when the window is closed. He looks in about every half hour, only when the Mac is on power. Turn on *Open at login* in his menu if he should start by himself. The log is under *More*, and its CSV shows whether the Mac was locked during a run.

What differs from the iPhone is in `LateDeveloper/Mac/` and `LateDeveloper/Screens/Here.swift`. Code that only works on the iPhone needs `#if os(iOS)`, because CI builds and tests both.

## Send it to TestFlight

Run the *TestFlight* workflow under *Actions*. Setup and details are in [docs/testflight.md](docs/testflight.md). Once the app is installed from TestFlight, set up the automations from steps 3 and 4 above.

## Reading the log

- **Days with 10+ minutes** is the number that matters. Most days means that the idea holds.
- **On CarPlay** only covers CarPlay. A car on plain Bluetooth counts as "everywhere else", but its name is in the CSV.
- **Ended without warning** means that iOS killed the app. The time shown is up to the last heartbeat.
- **Frozen** is time when iOS paused the app. It is not counted as running.

## Try the background task without waiting

With the app running from Xcode on a real iPhone, pause it and enter:

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"dk.latedeveloper.app.processing"]
```
