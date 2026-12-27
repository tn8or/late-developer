# Store screenshots

The pictures for Google Play, in English and Danish, and the plain screens for the site.

Run the *Screenshots* workflow under *Actions* and download `screenshots`:

- `framed/` is ready for Google Play: 1080 by 1920, named by language and in the order they stand in the store.
- `raw/` holds the plain screens by language, straight from the phone.

It is the release build, so nothing that is only for testing is in the pictures. Nothing in them is staged. `StoreScreenshots.kt` puts the [demo photos](../photos/README.md) in an emulator's library, and the app finds, develops and saves them by itself. Only the order is helped along: a single photo first, then the trip. A trip is only a trip for someone who lives elsewhere, so the library also has twelve plain brown "photos" from another town. They are never in a picture.

The Danish pictures show the app in Danish. The test looks its texts up in the app, so a new wording needs no change here.

The rabbit is the app maker's own photo. It is from July 2026. Its file has no date, so the test gives it one in that month.

## Change something

- **Captions, colours and order** are in `SCREENS` in `frame.mjs`. To see a change without an emulator, use the `raw` folder from the last run: `node design/screenshots/frame.mjs raw framed`.
- **Another screen** is one more `take("07-name")` in `StoreScreenshots.kt`, and one more line in `SCREENS`.
- **Another device** is a folder under `raw/` with the same file names, one folder per language inside it, and its size in `DEVICES`.
