# Repairing shaken photos

A trial for the level "Hold kameraet stille" (LATE-59). It isn't part of the apps.

`repair.py` reads photos from a folder and puts a sheet for each in another: before, after the shake model, and after the gentle model. It fetches the models once, about 440 MB, and checks that they are the right ones. The photos stay on the computer.

| Model | What it does | Licence |
| --- | --- | --- |
| [NAFNet](https://github.com/megvii-research/NAFNet), REDS, width 64 | The shake model. Strong, but draws eyes that weren't visible and skin texture out of noise | MIT |
| [MAXIM](https://github.com/google-research/maxim), RealBlur-J | The gentle model. Learned from photos that really were shaken. Changes less, and stands noise. About five times slower | Apache 2.0 |

Tried and dropped: [Restormer](https://github.com/swz30/Restormer) for photos out of focus changed almost nothing on real ones. [DeMoE](https://huggingface.co/Cidaut/DeMoE) handles both shake and focus, but may not be used in a paid app (CC BY-NC-SA). NAFNet GoPro, width 64, did worse than both on faces shaken on the computer.

Tommy's limit, 2026-12-27: a photo with a heavily shaken face is not repaired, because the model guesses the eyes and the mouth. Seen on their own photos: "s008" still looks like itself, but "øjnene blev ret scary" in s004, both with the shake model.
