# Late Developer

*Your photos, developed while you were busy.*

Late Developer will go through your library while your phone is charging, pick a few photos you'd forgotten about, and give them a gentle polish. No photos in the cloud. Your originals stay exactly as they were, unless you ask for them to be edited.

## Where it is now

This first version touches no photos. It is a log that answers one question: how much time does iOS give the app while the phone charges, at a desk or in the car?

It asks for time and records each round:

| Source | How it starts | Stops after |
| --- | --- | --- |
| Background task | iOS picks a quiet moment on power (`BGProcessingTask`) | The photos are done, or iOS stops it after about 5 minutes |

When he is done he leaves the phone alone for about eight hours, or two if something was in his way, such as no Wi-Fi. Build 138 and earlier also asked for short rounds of 20 seconds (`BGAppRefreshTask`).

Every ten seconds it notes that it is still running, along with battery, power, lock state, heat and audio output. The log stays on the phone unless you share it yourself.

## Put it on your phone

You need Xcode 27 and an iPhone with iOS 27.

1. Open `LateDeveloper.xcodeproj`. Under *Signing & Capabilities*, choose your team.
2. Run it on your iPhone, then press Stop in Xcode and open the app from the Home Screen. A run under the debugger does not behave like a normal one.
3. Use the phone as usual for a week. Don't swipe the app away in the app switcher, because iOS then stops waking it.
4. Share the log as CSV with the button in the top corner.

To measure on two phones, install the app on both and share one file from each, because the log stays on its own phone. The file name and the first column show the model, such as `iPhone13,2` for an iPhone 12. Two phones of the same model look alike, so rename the files yourself.

## On an iPad

The iPad app is the iPhone app with more room. How a screen uses its space is decided by `StagePlan` in `LateDeveloper/Screens/Look.swift`, which only looks at the space. So an iPad, an iPad window and a Mac window of the same size look the same: in a wide, low one the words and buttons stand beside the photo, and in a tall one the photo and Dodge grow. When a photo is shown larger than its preview is sharp, it is drawn again from the original.

It has only been tried in the simulator, so how much time iPadOS gives it in the background isn't known.

To look at it, run the *iPhone screenshots* workflow with an iPad chosen, upright or on its side. A debug build on a Mac opens in a given size with `-window 1400x900`.

## Put it on your Mac

The Mac app is built from the same target as the iPhone app, so a new screen or rule is in both. You need macOS 27. In Xcode, choose *My Mac* and run it.

Dodge sits in the menu bar and carries on when the window is closed. He looks in about every half hour, only when the Mac is on power, and takes it easy: at most one new suggestion a day, never more than three waiting (four if one has a photo taken since last time), and five minutes at a time with a big library (`Darkroom/Pace.swift`). When a find is shown is the same on all devices (`DarkroomTime` in the shared rules): most often the next day, but his mood may skip a day or bring a second one, and a full roll of 24 photos brings the next one the same day. What was photographed since last time goes first. Turn on *Open at login* in his menu if he should start by himself. The log is under *More*, and its CSV shows whether the Mac was locked during a run.

To have a photo developed right away, open it in Finder with *Open With* and Late Developer. The app may only read that one file, works on a private copy, and never changes or deletes the file. What you keep is added to Photos. If the app recognises the photo, it works from the one in your library instead.

What differs from the iPhone is in `LateDeveloper/Mac/` and `LateDeveloper/Screens/Here.swift`. Code that only works on the iPhone needs `#if os(iOS)`, because CI builds and tests both.

## Anonymous statistics

After ten decisions the app asks once if it may send numbers about its edits to latedeveloper.dk, at most once a week. They are off until you say yes. *Statistics* under *More* turns them on and off, and shows what is waiting to be sent. What they hold is decided by `Statistics.swift` in the shared rules. A debug build never sends anything, but a TestFlight build does. TestFlight builds also have a button on that page that sends what is waiting right away. It goes away when the app leaves TestFlight (LATE-72).

## Send an error to the developer

When something you kept couldn't be saved, the screen that says so has a button that sends the error to latedeveloper.dk. The log has the same button for the newest error. You see everything that is sent first, and nothing goes by itself.

Only the newest error is sent: what the app was doing and what went wrong, with the model, the system and the app's version. It is `problem` on an entry in the log, and never says which photos, where they were taken or who is in them. Keep it that way: use `EditProblem.name(of:)` and never an error's description, which can have a file name in it. What may be sent is decided by `ErrorReport.swift` in the shared rules, and `site/README.md` says how to read what has arrived. A debug build never sends anything.

## Languages

The app is in Danish when the iPhone or Mac is, or when Danish is chosen for the app in Settings. Otherwise it is in English.

- Texts on the screens are in `LateDeveloper/Localizable.xcstrings`, with the English in the code as the key. CI fails if one has no Danish (`ci/check-danish.sh`).
- The question about photos is in `InfoPlist.xcstrings`.
- Sentences about the photos come from `Caption` in `LateDeveloperKit`, with their cases in `shared-tests/telling.json`.
- The shared log is always in English, so logs from different phones can be compared.

To see a debug build in Danish, launch it with `-AppleLanguages "(da)" -AppleLocale da_DK`.

## Send it to TestFlight

Run the *TestFlight* workflow under *Actions*. Setup and details are in [docs/testflight.md](docs/testflight.md).

## Reading the log

- **Days with 10+ minutes** is the number that matters. Most days means that the idea holds.
- **On CarPlay** only covers CarPlay. A car on plain Bluetooth counts as "everywhere else", but its name is in the CSV.
- **Background task:** expect about 5 minutes every half hour on power. Stopping earlier does not bring the next run sooner.
- **Ended without warning** means that iOS killed the app. The time shown is up to the last heartbeat.
- **While the app was open** is work he did with the app on screen. It is not counted as background time.
- The last column of the CSV says why he stopped, and what became of the suggestions he made that day. It never says which photos, where they were taken or who is in them.
- **Frozen** is time when iOS paused the app. It is not counted as running.

## How far he may go

Under *More* on iPhone and Mac, and under *Log* on Android, you choose between three steps. Each does what the one before it does, and more:

- **Classic developing** is the default: crop, light, colours and touches, all worked out from the photo itself.
- **Hold the camera still** also uses a sharper moment from the video of a shaken Live Photo or Motion Photo.
- **AI Balalaika** can be seen, but not chosen, because it isn't built.

The choice stays on the device and counts for the next photos. After a change, photos that would look clearly different can come back as new suggestions. The rules are in `Freedom`, in Swift and Kotlin, with their cases in `shared-tests/freedom.json`.

## Copy or edit

What you keep is saved as a copy next to the original. Under *More* on iPhone, iPad and Mac you can choose to have the original edited instead. Android has no such choice, because it has no way back to the original.

- **Getting it back:** the edit is one that Photos can take back with *Revert to Original*. If you change your mind while you look at a series, the app does that itself.
- **Photos may ask** before an app changes a photo. Apple's documentation says it does, but on an iPhone with iOS 27.2 it edited three without asking (LATE-187). So the app promises nothing about it, and a series is edited in one go when you leave it, and nothing is edited while the app isn't on screen. After a no, the app saves a copy and says so.
- **While he works** the page says which photo he is at, and when it is up to Photos. Afterwards the app looks at each photo, and only says it is saved if its own edit is there. The log says how many it saw. A download or a video that stands still is given up, so it can't hold up the others. Photos never finishes a Live Photo with extra video tracks, as from newer iPhones, if its sound is off, so such a one is saved with a sound too low to hear. One that stands still anyway is tried once more. Photos that can't be made ready stay kept, and you can try again or take copies. Until they are saved, the first screen says how many are waiting, also after a restart. Why it failed is in the log. If the app is quit right after your yes, it finds its own edits the next time and doesn't make them again.
- **In the album too:** the edited original is added to the album "Late Developer", like the copies, and stays in the albums it was in. It is known from a copy by the app's edit. If you take the edit back in Photos, it stays in the album and isn't suggested again.
- **A photo you have edited yourself** is edited on top of that, and the app warns you before you keep it. Photos only keeps the first version and the last, so your own edit can't be brought back: *Revert to Original*, and changing your mind in the app, go to the camera's photo. The edit is named `dk.latedeveloper.app.original.on-edit`, and the app never suggests that photo again. Without the warning you get a copy.
- **A Portrait photo** needs no warning, although the camera stores its blurred background as an edit. That is recognised by the name of the camera (`com.apple.camera`) on the edit. After *Revert to Original* you may have to turn Portrait on again to get the blur back.
- **A photo that may not be changed,** such as one that was shared to the app, gets a copy, and the app says so.
- **A photo the app has edited** is always read without that edit, so it is never developed twice. It is recognised by the name `dk.latedeveloper.app.original` on the edit. Copies have another name.

The code is in `PhotoEdit.swift`.

## People and animals

The app can learn who is in the photos, under *People and animals*. That is under *More* on iPhone and Mac, and in the *Log* on Android. Nothing is looked for before you say yes there. Faces and names stay on the device and are left out of backups, and *Forget everyone* deletes them at once.

- **People:** a name goes for everyone who looks like the same one, also in photos found later.
- **Animals:** they look too much alike for that. He asks about a few at a time, with the names it may be, and only the ones you agree to get the name.
- **When he asks:** at most five a day by himself, those in most photos first, and the rest the next day. No answer counts as *not now*, and then he waits a month. All of them can always be named from the page.
- **Names before the photo:** once someone has a name, he asks about the new faces in a find right before he shows it. With more of them than he may ask about that day, another find comes first. Asked is enough, whatever the answer was, and a find is never held back when there is no other.
- **That isn't Ida:** under before and after there is a button for everyone he knows in the photo. He remembers the answer, and it can be undone until you move on.
- **Who is this?** is there too, for those he has seen in at least five photos. For an animal that looks like one with a name it says *Is it Nougat?*
- **You know them already** joins a new look to someone who has a name.
- Photos with someone you don't want to see are not suggested.
- **The line about a photo or a trip** names up to three who are in at least half of the photos: "Found that trip with Ida, Tom and Nougat from last July." Notifications never have names in them.

The rules are shared (`people.json` in `shared-tests/`).

## One more round

Builds from Xcode and TestFlight have a button in the top corner that makes one new suggestion right away, also on battery and when enough is waiting. A version from the App Store doesn't show it: the app checks at launch how it was installed. It goes away when the app leaves TestFlight (LATE-72).

## Try the background task without waiting

With the app running from Xcode on a real iPhone, pause it and enter:

```
e -l objc -- (void)[[BGTaskScheduler sharedScheduler] _simulateLaunchForTaskWithIdentifier:@"dk.latedeveloper.app.processing"]
```

## Android

The Android app in `android/` asks the same question as the iPhone app, and one more: does the graphics chip work while the app is in the background?

| Entry | How it starts | Stops after |
| --- | --- | --- |
| Charging job | Android starts it on power, at a desk or in the car (`JobScheduler`). The next one is queued when it ends | 30 minutes |
| Check | About every 15 minutes, also on battery | At once. It only notes the state of the phone and what the next run is waiting for |

Once a minute during a run, unless the app is on screen, it draws a 12-megapixel picture on the graphics chip and checks the result. The app uses the internet for two things, both to latedeveloper.dk. Anonymous statistics on the edits are sent at most once a week. They are off until you say yes, and *Statistics* under *Log* shows what is waiting. And you can send the newest error to the developer, from the screen that says a copy wasn't saved or from *Log*. You see all of it first, and nothing goes by itself. `Problems.kt` keeps that error, with the kind of error and where in the code it happened, never its message, which can name a photo. A debug build never sends anything. The test version on Google Play never sends statistics, but it can send an error.

While it runs, the app also works in the darkroom, and that is what you see when you open it. The log is under *Log*. How many photos a run looked at and developed is in the CSV.

You can also share a photo to Late Developer from any app, and it is developed at once, on battery too. If the app recognises it, it works from the original in your library. If not, it keeps a private copy until you have saved it, or can no longer change your mind.

### Put it on your phone

You need Android 12 or later.

1. Open `android/` in Android Studio and run the app on your phone. Or open the latest *Android* run on `main` under *Actions*, download `late-developer-debug-apk`, unzip it and install it with `adb install app-debug.apk`.
2. Open the app once from the home screen, then use the phone as usual for a week. Leave the battery settings alone, so the log shows what everyone else would get.
3. Don't use *Force stop*. Android then stops waking the app until you open it again.
4. Open *Log* at the top right, then press *Share log* to get the CSV.

An APK from *Actions* is signed with a new key every time. To replace it with a newer one you have to uninstall it first, and that deletes the log, so share it before you do.

Through Google Play it is easier, and updates keep the log. See [docs/google-play.md](docs/google-play.md).

### One more round

Debug builds and the test version on Google Play have a button in the top corner that makes one new suggestion right away, also on battery and when 14 are waiting. Release builds don't have it, and it goes away when testing is over (LATE-72).

### Reading the log

- **Days with 10+ minutes** is still the number that matters.
- **On Android Auto** only covers Android Auto. A car on plain Bluetooth counts as "everywhere else", but its name is in the CSV.
- **Checks on power without a run** counts the times the phone had power that Android didn't let the app use. The checks are only in the CSV, with the reason on Android 16 and later.
- **Waits for: charging,** while the phone is on power, is normal at first. Below 90% Android doesn't count the phone as charging until it has seen the level rise for a while, so a short drive can end before a run starts.
- **Ended without warning** comes with Android's own reason, if it gave one. Android keeps the job, but the next run can take a few minutes to start on a phone nobody touches.

### Languages

The app is in Danish when the phone, or the app under *App languages* in Android's settings, is set to Danish. Otherwise it is in English.

- Texts on the screens are in `app/src/main/res/values/strings.xml` and `values-da/strings.xml`. Add every new one to both.
- Sentences about the photos come from `Caption`, in Swift and Kotlin, with their cases in `shared-tests/telling.json`.
- The shared log is always in English, so logs from different phones can be compared.

### Test it

```
cd android
./gradlew :core:test --configure-on-demand   # the log, without the Android SDK
./gradlew :app:assembleDebug
./gradlew :darkroom:test --configure-on-demand   # picking, developing and what each tap does, without the Android SDK
./gradlew :photos:connectedDebugAndroidTest :app:connectedDebugAndroidTest   # the same on a running emulator. Never touches a real phone
ci/smoke-test.sh app/build/outputs/apk/debug/app-debug.apk /tmp/smoke   # needs a running emulator
```

The smoke test plugs the emulator in and out and checks that Android starts, stops and restarts the job. It can't show how much time a real phone gives.
