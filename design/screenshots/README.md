# Store screenshots

The pictures for Google Play and the App Store, in English and Danish, and the plain screens for the site.

## Google Play

Run the *Screenshots* workflow under *Actions* and download `screenshots`:

- `framed/` is ready for Google Play: 1080 by 1920, named by language and in the order they stand in the store.
- `raw/` holds the plain screens by language, straight from the phone.

It is the release build, so nothing that is only for testing is in the pictures. Nothing in them is staged. `StoreScreenshots.kt` puts the [demo photos](../photos/README.md) in an emulator's library, and the app finds, develops and saves them by itself. Only the order is helped along: a single photo first, then the trip. A trip is only a trip for someone who lives elsewhere, so the library also has twelve plain brown "photos" from another town. They are never in a picture.

The Danish pictures show the app in Danish. The test looks its texts up in the app, so a new wording needs no change here.

The rabbit is the app maker's own photo. It is from July 2026. Its file has no date, so the test gives it one in that month.

## App Store

Run the *App Store screenshots* workflow and download `raw-iphone`, `raw-ipad` and `raw-mac`. Put them in one folder as `raw/iphone`, `raw/ipad` and `raw/mac`, and run `node design/screenshots/frame.mjs raw framed` (needs Playwright with Chromium). `framed/` then holds the large iPhone (1320 by 2868), the medium one (1206 by 2622), the iPad (2064 by 2752) and the Mac (2880 by 1800).

These differ from the ones for Google Play in two ways:

- It is a debug build, because `Screens/StoreSample.swift` is left out of the release build. The buttons that only test builds have don't show, but check that nothing else for testing is in the pictures.
- The rabbit and the trip are picked out beforehand. The app still develops them by itself, with the same rules and models as for any photo.

The Macs in CI have no Retina screen, so `retina.m` gives them one that nobody sees. The pictures of the window should be 1120 by 1640. At half of that they are blurred in the store.

Take new ones when the screens have changed, and always from the version that goes to the App Store. From April 2027 Apple also asks for iPhone Duo pictures from apps built with the iOS 27.1 SDK or later ([sizes](https://developer.apple.com/help/app-store-connect/reference/app-information/screenshot-specifications/)).

## Change something

- **Captions, colours and order** are in `SCREENS` in `frame.mjs`. To see a change without an emulator, use the `raw` folder from the last run: `node design/screenshots/frame.mjs raw framed`.
- **Another screen** is one more `take("07-name")` in `StoreScreenshots.kt`, and one more line in `SCREENS`. For the App Store it is one more page in `StoreSample.swift` and `take-apple.sh`.
- **Another device** is a folder under `raw/` with the same file names, one folder per language inside it, and its size in `DEVICES`. A device can have its own caption, as the iPad and the Mac have.
