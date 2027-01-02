# The Android app on Google Play

The Android app reaches the test phone through Google Play's *internal testing* (LATE-151). Written in December 2026 from Google's help pages, without access to Play Console, so the names of buttons may differ.

## A new test version

1. Run *Actions → Google Play → Run workflow* on `main`. It takes the tests that need no phone, builds the app and signs it with the upload key. Check first that the *Android* and *Android photos* runs for the last Android change are green, because this one doesn't wait for them.
2. Download `late-developer-google-play` at the bottom of the run and unzip it.
3. In Play Console, under *Test and release → Testing → Internal testing*, choose *Create new release*, upload the `.aab` file, and publish.

The phone then gets it as an ordinary update and keeps what the app has learned. The version code is 100 plus the number of the run, because Google only takes a higher number than last time.

The test version is built like the release, with two differences: it has the button for one more round, and it never sends the anonymous statistics. It can send an error to the developer, like the release. Both differences go when testing is over (LATE-72).

## One-time setup

Only the owner of the developer account can do this.

1. **Show Google an Android phone.** Play Console has a task for it on the front page. Scan its QR code with the phone, install the Play Console app, sign in as the account's owner and press *Verify*.
2. **The upload key.** On your own computer, outside the repo:

   ```
   keytool -genkeypair -keystore ~/late-developer-upload.jks -alias upload -keyalg RSA -keysize 4096 -validity 10000 -dname "CN=Late Developer"
   ```

   On a Mac without Java, use the one in Android Studio: `"/Applications/Android Studio.app/Contents/jbr/Contents/Home/bin/keytool"`. Choose a password, and keep it and the file in your password manager.
3. **The secrets.** In this repository, under *Settings → Environments*, create `google-play` and allow only the branch `main`. Add two secrets in the environment, not in the repository:
   - `PLAY_UPLOAD_KEY`: the key as text. `base64 -i ~/late-developer-upload.jks | pbcopy` puts it on the clipboard
   - `PLAY_UPLOAD_PASSWORD`: the password
4. **The app.** In Play Console, choose *Create app*: Late Developer, an app, free.
5. **The first version.** As above. Let Google make the app signing key, which is the default. The first upload fixes the app's id, `dk.latedeveloper.app`, for good.
6. **The testers.** On the *Testers* tab, make an email list with the Google account that is on the phone. Then open the link from that tab on the phone, accept, and install from Google Play.

If the upload key is lost or gets out, make a new one and ask for a reset under *App signing* in Play Console. The key that people's phones check is Google's, so nobody loses the app.

## What Google asks for, and when

- **Internal test:** up to 100 people. Can start before the page in the store and the forms are done.
- **Closed test:** a personal developer account made after 13 November 2023 must have at least 12 testers, all signed up for 14 days in a row, before it may apply to publish the app. The answer usually takes up to 7 days. The store page and all the forms must be done first. Someone who is in the internal test can't be counted at the same time.
- **Privacy answers:** [store-privacy.md](store-privacy.md). Not needed for the internal test.
- **Access to photos:** Google only lets an app read the whole photo library if that is what the app is about, and may ask for a reason. It may ask already at the first upload. Text to paste in:

  ```
  Late Developer goes through the user's photo library while the phone is charging, finds photos the user has forgotten, and develops a copy of the best ones. The user then sees before and after, and keeps or discards the copy. The app has to see the whole library, because the user doesn't know which photos are worth finding. The photo picker can't do that, since it only gives the photos the user chooses. All of it happens on the phone, and no photo leaves it. If the user only gives access to some photos, the app works with those.
  ```

Sources: [testing](https://support.google.com/googleplay/android-developer/answer/9845334), [new personal accounts](https://support.google.com/googleplay/android-developer/answer/14151465), [showing a phone](https://support.google.com/googleplay/android-developer/answer/14316361), [signing](https://support.google.com/googleplay/android-developer/answer/9842756), [access to photos](https://support.google.com/googleplay/android-developer/answer/14115180).
