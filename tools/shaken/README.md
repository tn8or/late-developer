# The judge of shaken photos

`Shaken` in the rules measures how fast light changes across small distances in 64 fields of a photo, and a small judge of 60 tiny decision trees weighs the numbers. It is the same in Swift and Kotlin, takes about 8 kB and needs no model file.

`train.py` makes the judge. It writes `trees.txt`, which goes into `ShakenTrees.swift` and `ShakenTrees.kt`, and prints `start`, which goes into `Shaken.swift` and `Shaken.kt`. Then the numbers in `shared-tests/shaken.json` have to follow.

## Photos it learns from

Never commit any of them.

| In the folder | What | From |
| --- | --- | --- |
| `coco.parquet` | 2,476 everyday photos. The script also makes shaken, unfocused and panned ones out of them, and ones with a soft background | [COCO](https://huggingface.co/datasets/detection-datasets/coco), the first `val` file |
| `openimages/*.jpg` | 4,652 everyday photos, 1,652 of them with a large face | [Open Images](https://storage.googleapis.com/openimages/web/index.html), CC BY 2.0. From the `validation` part: every photo with a box "Human face" over 3% of it, and 3,000 without |
| `faces.txt` | The names of those 1,652, one a line, without `.jpg` | The boxes of Open Images |
| `realblur/` | The same scenes with a still and a shaking camera | [RealBlur-Tele](https://huggingface.co/datasets/rimchang/RealBlur), CC BY 4.0. The first 1.5 GB of the archive is enough |

`check/` holds [350 scenes](https://huggingface.co/datasets/MinhLe999/Kaggle-Blurry-set), most of them taken with phones, each one sharp, shaken and out of focus. They are only used to see how good the judge is, and it never learns from them.

The photos are made grainy and a little soft too, and still count as sharp. Phones do that to faces and in poor light, and a judge that had not seen it pushed good portraits far down.

## How good it is

Calling a photo shaken here means a chance above one half. The apps have no such limit, a photo sinks by its chance.

| Photos it had never seen | Called shaken |
| --- | --- |
| 350 scenes: shaken, out of focus, sharp | 77%, 90%, 0.6% |
| Everyday photos | 2% |
| Everyday photos with a large face | 8%, and some of those really are soft |
| Everyday photos made shaken, made unfocused | 86%, 98% |

Of the three photos of a scene, the sharp one always wins. With a judge of how good a photo looks (NIMA, on Android) alone it wins 58%.

An earlier judge, without the photos of faces and the grainy and soft ones, found more of the lightly shaken photos (93%), but called 35% of the photos with a large face shaken.

A MobileNetV3 trained on the same task was no better than that earlier judge, and would have been a model file to carry in all three apps. 256 pixels hid too much, and 1,024 made it less sure.

It can't see that only the subject is blurred and the background sharp. To the judge, that photo has a sharp part.
