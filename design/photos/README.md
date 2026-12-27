# Demo photos

Real photos for latedeveloper.dk (LATE-24), and later for the app's demo screens. They are the only photos that belong in this repo.

The rabbit is the app maker's own photo. It is here for this app and is not CC0. The copy is smaller than the original, in sRGB, and holds no metadata. Otherwise it is as it was received.

The five from the trip are from Wikimedia Commons, under [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/): free to use and change, with no credit required. Checked on 2026-12-26.

| File in `originals/` | Source | Used for |
| --- | --- | --- |
| `rabbit.jpg` | The app maker's own | Before and after |
| `beacon.jpg` | [Light beacon at Nørre Vorupør 1](https://commons.wikimedia.org/wiki/File:Light_beacon_at_N%C3%B8rre_Vorup%C3%B8r_1.jpg), 2017-04-14 | The trip, and the print in the darkroom |
| `beach.jpg` | [Looking down on Nørre Vorupør Strand](https://commons.wikimedia.org/wiki/File:Looking_down_on_N%C3%B8rre_Vorup%C3%B8r_Strand.jpg), 2017-04-14 | The trip |
| `truck.jpg` | [Plastic toy truck and pail in sand](https://commons.wikimedia.org/wiki/File:Plastic_toy_truck_and_pail_in_sand.jpg), 2017-04-14 | The trip |
| `steps.jpg` | [Wooden steps at Nørre Vorupør Strand](https://commons.wikimedia.org/wiki/File:Wooden_steps_at_N%C3%B8rre_Vorup%C3%B8r_Strand.jpg), 2017-04-14 | The trip |
| `boat.jpg` | [Stern of Maagen at Nørre Vorupør](https://commons.wikimedia.org/wiki/File:Stern_of_Maagen_at_N%C3%B8rre_Vorup%C3%B8r.jpg), 2017-04-14 | The trip |

All five are by [W.carter](https://commons.wikimedia.org/wiki/User:W.carter). They are smaller than on Commons, and otherwise unchanged.

## Making the site's photos

The app's two models are not in the repo. Fetch them once, from the addresses in `android/photos/build.gradle.kts`, to `models/yolox.tflite` and `models/yunet.tflite`. Then:

```sh
pip install ai-edge-litert numpy
gradle -p design/photos run
```

This only compiles together with the straightening from LATE-43 (PR 33). The before and after photo was made with it, on 2026-12-27.

This writes `site/static/img/photos/`. Then draw the pictures for shared links again, see `site/scripts/images.mjs`.

**Before and after.** `rabbit.jpg` was crooked from the start and is used as it is. It is the Android app's own code all the way: it finds the lean, looks for people and things with its models, and chooses light, style and crop as for any photo. Nothing is given by hand. One thing is missing: it does not measure depth, so it never gives a blurred background or a bulge, which the app might. Keep it that way: if a rule changes, run this again and check that the heading on the front page still says what was done.

**The trip.** The light and the shared style come from the app's rules. The models are not asked.

An iPhone looks for the horizon with Apple's Vision, so its result may differ a little.
