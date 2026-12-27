# The judge of shaken photos

`Shaken` in the rules measures how fast light changes across small distances in 64 fields of a photo, and a small judge of 60 tiny decision trees weighs the numbers. It is the same in Swift and Kotlin, takes about 8 kB and needs no model file.

`train.py` makes the judge. It writes `trees.txt`, which goes into `ShakenTrees.swift` and `ShakenTrees.kt`, and prints `start`, which goes into `Shaken.swift` and `Shaken.kt`. Then the numbers in `shared-tests/shaken.json` have to follow.

## Photos it learns from

Never commit any of them.

| In the folder | What | From |
| --- | --- | --- |
| `coco.parquet` | 2,476 everyday photos. The script also makes shaken, unfocused and panned ones out of them, and ones with a soft background | [COCO](https://huggingface.co/datasets/detection-datasets/coco), the first `val` file |
| `realblur/` | The same scenes with a still and a shaking camera | [RealBlur-Tele](https://huggingface.co/datasets/rimchang/RealBlur), CC BY 4.0. The first 1.5 GB of the archive is enough |

`check/` holds [350 scenes](https://huggingface.co/datasets/MinhLe999/Kaggle-Blurry-set), most of them taken with phones, each one sharp, shaken and out of focus. They are only used to see how good the judge is, and it never learns from them.

## How good it is

On the 350 scenes it had never seen: it calls 93% of the shaken and 97% of the unfocused photos shaken, and 11% of the sharp ones. Those 11% only sink in the ranking, they are not thrown away. Of the three photos of a scene, the sharp one wins 97% of the time. With a judge of how good a photo looks (NIMA, on Android) alone it wins 58%.

A MobileNetV3 trained on the same task was no better, and would have been a model file to carry in all three apps. 256 pixels hid too much, and 1,024 made it less sure.

It can't see that only the subject is blurred and the background sharp. To the judge, that photo has a sharp part.
