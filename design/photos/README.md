# Demo photos

Real photos for latedeveloper.dk (LATE-24), and later for the app's demo screens. They are stock photos, and the only photos that belong in this repo.

All six are by [W.carter](https://commons.wikimedia.org/wiki/User:W.carter) on Wikimedia Commons, under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/): free to use and change, with no credit required. Checked on 2026-12-26.

| File in `originals/` | Source | Used for |
| --- | --- | --- |
| `marina.jpg` | [Holma Marina 3](https://commons.wikimedia.org/wiki/File:Holma_Marina_3.jpg), 2017-06-03 | Before and after |
| `beacon.jpg` | [Light beacon at Nørre Vorupør 1](https://commons.wikimedia.org/wiki/File:Light_beacon_at_N%C3%B8rre_Vorup%C3%B8r_1.jpg), 2017-04-14 | The trip, and the print in the darkroom |
| `beach.jpg` | [Looking down on Nørre Vorupør Strand](https://commons.wikimedia.org/wiki/File:Looking_down_on_N%C3%B8rre_Vorup%C3%B8r_Strand.jpg), 2017-04-14 | The trip |
| `truck.jpg` | [Plastic toy truck and pail in sand](https://commons.wikimedia.org/wiki/File:Plastic_toy_truck_and_pail_in_sand.jpg), 2017-04-14 | The trip |
| `steps.jpg` | [Wooden steps at Nørre Vorupør Strand](https://commons.wikimedia.org/wiki/File:Wooden_steps_at_N%C3%B8rre_Vorup%C3%B8r_Strand.jpg), 2017-04-14 | The trip |
| `boat.jpg` | [Stern of Maagen at Nørre Vorupør](https://commons.wikimedia.org/wiki/File:Stern_of_Maagen_at_N%C3%B8rre_Vorup%C3%B8r.jpg), 2017-04-14 | The trip |

They are smaller than on Commons, and otherwise unchanged.

## Making the site's photos

```sh
gradle -p design/photos run
```

This writes `site/static/img/photos/` with the app's own Kotlin rules (`android/rules`), so the site shows what the app does. Then draw the pictures for shared links again, see `site/scripts/images.mjs`.

The before picture is made worse on purpose: `Snapshot` in `src/Main.kt` cuts a crooked, dark frame out of `marina.jpg`. The rules then choose light, colour and crop. Three things are given by hand:

- **The lean and the boat.** On a phone a model finds them. The Android horizon finder doesn't trust this uneven tree line, so an Android phone would leave this photo crooked. What Apple's Vision makes of it hasn't been tried.
- **The warm style.** The rules start with muted, and pick warm for someone who has kept warm photos.
