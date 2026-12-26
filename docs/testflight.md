# TestFlight builds

Started by hand: *Actions → TestFlight → Run workflow* on `main`. The run:

1. waits until CI has finished for the same commit, and stops if it did not pass. CI skips the iPhone job for commits that only touch the website, the Android app or the docs, and such a commit counts as passed;
2. works out the version from the `v*` tags. The build number is 100 plus the run number, so every upload is higher than the last;
3. builds the app, signs it with an App Store Connect API key, and checks the signed app;
4. uploads it. Apple then needs 10-30 minutes before it shows up in TestFlight.

## Versions and releases

- **`none`** (the default) uploads a test build of the next patch version, with no tag or release.
- **`patch`, `minor` or `major`** makes a release: after the upload, the commit is tagged and a GitHub release lists the pull requests merged since the last version.
- **A typed version** wins over the bump. The current version makes another test build of it, and a lower one is refused.

The version in the Xcode project is only used for local builds.

## Differences from Queuecumber's workflow

- It runs on GitHub's Macs, not on a self-hosted one. The signing key is written to a machine that is wiped after the run, so the separate signing keychain isn't needed.
- There is one app for one platform, so there is no platform choice.
- The app has no entitlements yet. The check before the upload looks at the signature, bundle ID, version and profile instead. When iCloud is added, bring over `ci/check-entitlements.sh` and put the entitlements back after archiving.
- There are no Podcast Index keys and no XcodeGen step, because the app uses neither.

## One-time setup

1. **API key.** In App Store Connect, under *Users and Access → Integrations → App Store Connect API → Team Keys*, create a key with the **Admin** role. Signing in the cloud needs Admin. The `.p8` file can only be downloaded once.
2. **Environment.** In this repository, under *Settings → Environments*, create `testflight` and allow only the branch `main`.
3. **Secrets** in that environment, not in the repository, so no other workflow can read them:
   - `ASC_KEY_ID`: the Key ID
   - `ASC_ISSUER_ID`: the Issuer ID shown above the list of keys
   - `ASC_KEY_P8`: everything in the `.p8` file, including the BEGIN and END lines
4. **Tester.** In App Store Connect, open the app, create a group under *TestFlight → Internal Testing*, add yourself and turn on automatic distribution. Internal testers don't need a review.
