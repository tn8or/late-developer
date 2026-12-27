# A trial of trips and events

Compares the rules the app has now with the ones proposed in LATE-81, on a folder of photos. Not part of any app.

```
swift run -c release trips look <folder with photos> <work folder>
swift run -c release trips choose <work folder>
open <work folder>/index.html
```

With many series, `trips choose <work folder> 12` compares a fair mix of 12, and only asks about the rest whether they are real. Add an old work folder at the end to leave out series from the same time as one found there.

To judge a new version against what was preferred last time, add the earlier page and the letter preferred for each series. Only the series where the choice changed are shown:

```
swift run -c release trips choose <work folder> <earlier index.html> BBAAB
```

The first command needs a Mac with macOS 27. It only reads the photos. Run the second one again after changing a number in `Proposed.swift`; it doesn't look at the photos again.

| In the work folder | |
| --- | --- |
| `index.html` | Two choices for each series, side by side, without saying which rules made which. Loads nothing from the network |
| `key.txt` | Which is which. Not to be shown to the one who judges |
| `summary.txt` | Counts and months, no places |
| `seen.json`, `small/` | Times, places, scores and small copies. Private, like the photos |

Keep the work folder outside the repo, and never commit anything from it.
