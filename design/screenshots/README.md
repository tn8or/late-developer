# Store screenshots

The pictures for Google Play, in English and Danish, and the plain screens for the site.

Run the *Screenshots* workflow under *Actions* and download `screenshots`:

- `framed/` is ready for Google Play: 1080 by 1920, named by language and in the order they stand in the store.
- `raw/` holds the plain screens, straight from the phone.

Nothing in them is staged. `StoreScreenshots.kt` puts the [demo photos](../photos/README.md) in an emulator's library, and the app finds, develops and saves them by itself. Only the order is helped along: a single photo first, then the trip. A trip is only a trip for someone who lives elsewhere, so the library also has twelve plain brown "photos" from another town. They are never in a picture.

The app speaks English only, so the Danish pictures have a Danish caption around an English screen.

## Change something

- **Captions, colours and order** are in `SCREENS` in `frame.mjs`. To see a change without an emulator, use the `raw` folder from the last run: `node design/screenshots/frame.mjs raw framed`.
- **Another screen** is one more `take("07-name")` in `StoreScreenshots.kt`, and one more line in `SCREENS`.
- **Another device** is a folder under `raw/` with the same file names, and its size in `DEVICES`.
