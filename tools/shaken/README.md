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

`scenes/` holds [350 scenes](https://huggingface.co/datasets/MinhLe999/Kaggle-Blurry-set), most of them taken with phones, each one sharp, shaken and out of focus. Photos that really were shaken teach the judge more than made ones, so these and RealBlur count five times.

The photos are made grainy and a little soft too, and still count as sharp. Phones do that to faces and in poor light, and a judge that had not seen it pushed good portraits far down.

## How good it is

Calling a photo shaken here means a chance above one half. The apps have no such limit, a photo sinks by its chance.

Each photo is judged by a judge that never saw its scene.

| Photos | Called shaken |
| --- | --- |
| 350 scenes: shaken, out of focus, sharp | 89%, 92%, 1.4% |
| Everyday photos | 2% |
| Everyday photos with a large face | 10%, and some of those really are soft |
| Everyday photos made shaken, made unfocused | 92%, 98% |

Of the three photos of a scene, the sharp one wins 99.7% of the time. With a judge of how good a photo looks (NIMA, on Android) alone it wins 58%.

Two earlier judges were tried on a real library of 228 photos. The first, without faces and grainy and soft photos, found all five shaken ones but pushed good portraits far down. The second left those alone, but found only three of the five.

A MobileNetV3 was no better than the first judge, and would have been a model file to carry in all three apps. 256 pixels hid too much, and 1,024 made it less sure.

The iPhone and Mac apps don't use it for picking. There, Apple's own judge already put those five last, and this one only moved good photos.

It can't see that only the subject is blurred and the background sharp. To the judge, that photo has a sharp part.
