# TestFlight builds

Started by hand: *Actions → TestFlight → Run workflow* on `main`. The run:

1. waits until CI has finished for the same commit, and stops if it did not pass. CI skips the iPhone job for commits that only touch the website, the Android app or the docs, and such a commit counts as passed. CI builds both apps and runs the tests on the Mac. The same tests in the iPhone simulator are a check of their own, *iPhone tests*, which TestFlight doesn't wait for, so have a look at it before a release;
2. works out the version from the `v*` tags. The build number is 100 plus the run number, so every upload is higher than the last;
3. builds the iPhone app and the Mac app, or the one you chose, signs them with an App Store Connect API key, and checks the signed apps;
4. uploads them. Apple then needs 10-30 minutes before it shows up in TestFlight.;
5. writes *What to Test* on the build in Danish and English: everything new since the last external build, from [docs/changelog](changelog/README.md). If this fails, the build is still uploaded, and the run's summary has the text to paste in.

## Versions and releases

- **`none`** (the default) uploads a test build of the next patch version, with no tag or release.
- **`patch`, `minor` or `major`** makes a release: after the upload, the commit is tagged and a GitHub release lists the pull requests merged since the last version.
- **A typed version** wins over the bump. The current version makes another test build of it, and a lower one is refused.

The version in the Xcode project is only used for local builds.

## Differences from Queuecumber's workflow

- It runs on GitHub's Macs, not on a self-hosted one. The signing key is written to a machine that is wiped after the run, so the separate signing keychain isn't needed.
- The iPhone app and the Mac app come from the same target and share the version and build number.
- The iPhone app has no entitlements yet. The Mac app has the sandbox and access to photos, and the check before the upload makes sure they are still there. When iCloud is added, bring over `ci/check-entitlements.sh` and put the entitlements back after archiving.
- There are no Podcast Index keys and no XcodeGen step, because the app uses neither.

## One-time setup

1. **API key.** In App Store Connect, under *Users and Access → Integrations → App Store Connect API → Team Keys*, create a key with the **Admin** role. Signing in the cloud needs Admin. The `.p8` file can only be downloaded once.
2. **Environment.** In this repository, under *Settings → Environments*, create `testflight` and allow only the branch `main`.
3. **Secrets** in that environment, not in the repository, so no other workflow can read them:
   - `ASC_KEY_ID`: the Key ID
   - `ASC_ISSUER_ID`: the Issuer ID shown above the list of keys
   - `ASC_KEY_P8`: everything in the `.p8` file, including the BEGIN and END lines
4. **Tester.** In App Store Connect, open the app, create a group under *TestFlight → Internal Testing*, add yourself and turn on automatic distribution. Internal testers don't need a review.
5. **The Mac app.** In App Store Connect, open the app, press *Add Platform* in the sidebar and choose macOS. It uses the same bundle ID, so nothing new has to be registered. Until this is done the Mac upload fails, and *iPhone* can be chosen instead. Testers get the Mac app through the TestFlight app on the Mac.
