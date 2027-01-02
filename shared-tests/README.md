# Shared test data

Both apps check these files: the Swift package (`LateDeveloperKit/Tests`) and the Kotlin module (`android/rules/src/test`). Each file holds inputs and the results both must give. A rule changed on one side fails the other side's tests until it is changed there too.

| File | What it pins down |
| --- | --- |
| `proposals.json` | Every number the design marks as a proposal. Change one here, then in `Proposals.swift` and `Proposals.kt` |
| `basics.json` | The random generator, calendar days, ranks and near-duplicates |
| `shaken.json` | How likely it is that a picture is shaken. The pictures are grey squares, smeared the way a moving camera does |
| `sharper.json` | When a frame from a photo's own video is used instead of the photo |
| `picking.json` | Which single photo is picked, and why |
| `darkroom-time.json` | How long there is between two finds, by his mood and the photos taken meanwhile, which one comes next, what hangs on the line meanwhile and how clear it is, and which photos count as new |
| `series.json` | Finding trips, events and earlier years, and choosing the photos worth keeping |
| `freedom.json` | How far the app may go with a photo, which steps are ready, what a stored choice means, and when a photo comes back after a change |
| `developing.json` | Measuring, style, balance, and the colours that come out |
| `cropping.json` | Straightening, cropping, and where each point in the result comes from |
| `level.json` | How much a photo leans, read from its posts and walls, and when that can't be told |
| `standouts.json` | Things of another colour than the ground they lie on, which a closer crop may not cut |
| `touches.json` | Which photos get a blurred background or a bulge, and how much |
| `change.json` | How much of a photo a recipe changes, and when that is enough for a copy |
| `pictures.json` | Whole pictures, from recipe to result |
| `recipes.json` | The stored format |
| `buffer.json` | What may happen to a suggestion, and when, and what a decision teaches the app |
| `telling.json` | When to notify, and the line of text in English (`text`) and Danish (`danish`) |
| `people.json` | Which group a face or an animal belongs to, what the user's names and corrections do, who a series is "with", and who to ask about before a find is shown |
| `errors.json` | The exact report when someone sends an error, and what its text may hold. The website checks what it accepts against the same reports |
| `statistics.json` | What the anonymous statistics count, when to ask and send, and the exact report. The website checks what it accepts against the same reports |

## Writing cases

- Times are ISO 8601 with an offset. The offset decides the local day.
- `"repeat": {"count": 5, "every": 3600}` makes five photos an hour apart, named `id-1` to `id-5`.
- `"flags"` may be `screenshot`, `document`, `unavailable`, `shownAlone` (with `unavailable`), `inSeries` and `unseen`.
- `"description"` stands for what a platform says about a picture, and `"limit"` for how far apart two different ones are. Without a `limit` the platform has none.
- Boxes are `[x, y, width, height]`, from 0 to 1 with the origin at the top left.
- Colours may differ by 1 of 255 (2 in `pictures.json`), other numbers by 0.0001.
- Write what you expect by hand where you can. Colours marked `"from": "kotlin"` came from the Kotlin side, and Swift has to agree with them. To refill them: `SHARED_TESTS_WRITE=1 gradle -p android/rules test`.
