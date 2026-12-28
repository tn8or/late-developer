# What's new since the last external build

Every TestFlight build shows, under *What to Test*, everything a tester can notice since the last build that went to external testers. The TestFlight workflow writes it after the upload, in Danish and English. The app shows the same list by itself the first time a new build is opened, and again under *More*. It only does so in test builds (`LateDeveloper/Screens/WhatsNew.swift`). The list starts over when Tommy says that a build is the new external one.

## Add a line

A pull request that changes something a tester can notice in the iPhone or Mac app adds one file here, named after its branch, such as `LATE-131-drying-line.md`:

```
da: De næste billeder hænger nu til tørre på en snor, hvor de langsomt bliver tydelige.
en: The next finds now hang on a drying line, where they slowly clear up.
```

- Say what the tester sees, not what the code does. One sentence, no emoji and no `<`, which Apple refuses.
- For a change on only one of them, add a line `only: iPhone` or `only: Mac`.
- Two things to tell need two files. Always add a new file, because a file that was in the last external build isn't shown again.
- Tests, CI, Android and changes nobody can see need no file. A check on the pull request warns when the app has changed without one, but doesn't stop it.

See what the next build would say with `ci/changelog.py show`.

## When a build goes to external testers

Tommy says so. Then add that build to `external-builds.txt` in a pull request:

```
ci/changelog.py external 116 FULL_COMMIT_SHA 2027-01-04
```

The build number is 100 plus the number of the TestFlight run, and the run shows its commit. The next list has what came in after that commit, so nothing merged between the build and the decision is lost. The files stay here as history.

## The text at the bottom

`always.da.txt` and `always.en.txt` are what testers are always asked, and stand below the list in every build.
