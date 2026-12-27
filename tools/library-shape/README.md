# The shape of real photo libraries

Temporary (LATE-83). Testers can send us a summary of how their photo library is grouped, so the rules for trips and busy days (LATE-81) fit more than one person's photos. It must be gone before the first App Store review (LATE-84).

- **The page:** *More → Help with measuring*, on iPhone and Mac, only in builds from Xcode and TestFlight. It shows the whole summary. Nothing is sent until the button is pressed, and a build from Xcode can't send.
- **What is in it:** `LateDeveloperKit/Sources/Rules/LibraryShape/`. [example.json](example.json) is one from a made-up library, and [answers.json](answers.json) is every answer there can be. The tests of the rules check both, and write them again with `WRITE_EXAMPLE=1`.
- **Both sets of rules** are copies in that folder, so the comparison doesn't change when the rules in the app do (LATE-90).
- **What isn't:** photos, places, dates, months, seasons, names, ids, and exact numbers. Trips are counted one property at a time, and not described at all if there are only one or two.
- **At Cloudflare:** a Worker and a D1 database in the EU, both called `latedeveloper-library-shape-temporary`. They store the summary, but not when it came or from which address. From 15 February 2027 the Worker accepts nothing and empties the database.

`cloudflare.sh setup`, `show` and `remove` make it, print what has come in, and delete it. `test.sh` tests the Worker on your own machine.

## To remove it

1. Run `cloudflare.sh remove`.
2. Search the repository for `LATE-84` and `LibraryShape`, and delete this folder, `.github/workflows/library-shape.yml`, and the section on test versions in both languages of the privacy policy.
