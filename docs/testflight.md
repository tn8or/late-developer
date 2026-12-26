# TestFlight builds

*Actions → TestFlight → Run workflow* on `main` runs the tests, builds the app, signs it and uploads it to App Store Connect. Apple then needs 10-30 minutes before the build shows up in TestFlight. The build number is 100 plus the run number, so every upload is higher than the last.

It follows Queuecumber's workflow, with one difference: it runs on GitHub's own Macs, not on a self-hosted one. The signing key is therefore written to a GitHub machine that is wiped after the run.

## One-time setup

1. **API key.** In App Store Connect, under *Users and Access → Integrations → App Store Connect API → Team Keys*, create a key with the **Admin** role. Signing in the cloud needs Admin. The `.p8` file can only be downloaded once.
2. **Environment.** In this repository, under *Settings → Environments*, create `testflight` and allow only the branch `main`.
3. **Secrets** in that environment, not in the repository, so no other workflow can read them:
   - `ASC_KEY_ID`: the Key ID
   - `ASC_ISSUER_ID`: the Issuer ID shown above the list of keys
   - `ASC_KEY_P8`: everything in the `.p8` file, including the BEGIN and END lines
4. **Tester.** In App Store Connect, open the app, create a group under *TestFlight → Internal Testing*, add yourself and turn on automatic distribution. Internal testers don't need a review.
