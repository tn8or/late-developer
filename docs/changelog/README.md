# What's new for testers

Every TestFlight build shows, under *What to Test*, everything a tester can notice since build 115. The TestFlight workflow writes it after the upload, in Danish and English. The app shows the same list by itself the first time a new build is opened, and again under *More*. It only does so in test builds (`LateDeveloper/Screens/WhatsNew.swift`).

## Add a line

A pull request that changes something a tester can notice in the iPhone or Mac app adds one file here, named after its branch, such as `LATE-131-drying-line.md`:

```
da: De næste billeder hænger nu til tørre på en snor, hvor de langsomt bliver tydelige.
en: The next finds now hang on a drying line, where they slowly clear up.
```

- Say what the tester sees, not what the code does. One sentence, no emoji and no `<`, which Apple refuses.
- For a change on only one of them, add a line `only: iPhone` or `only: Mac`.
- Two things to tell need two files. Always add a new file, because an old one keeps its place in the list.
- Tests, CI, Android and changes nobody can see need no file. A check on the pull request warns when the app has changed without one, but doesn't stop it.

See what the next build would say with `ci/changelog.py show`.

## One long list

The list has everything since build 115, the first that went to external testers, newest first. It isn't cut when a new build goes out, so a tester who skips some misses nothing. Apple takes 4,000 bytes under *What to Test*: when the list gets longer than that, the oldest lines are replaced by how many more there are. The app always shows all of them.

To start it over some day, change `START_BUILD` and `START_COMMIT` in `ci/changelog.py`.

## The text at the bottom

`always.da.txt` and `always.en.txt` are what testers are always asked, and stand below the list in every build.
