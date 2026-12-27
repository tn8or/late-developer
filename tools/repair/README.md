# Repairing shaken photos

A trial for the level "Hold kameraet stille" (LATE-59). It isn't part of the apps.

`repair.py` reads photos from a folder and puts a sheet for each in another: before, after the model for shake, and after the model for photos out of focus. It fetches the models once, about 330 MB, and checks that they are the right ones. The photos stay on the computer.

| Model | For | Licence |
| --- | --- | --- |
| [NAFNet](https://github.com/megvii-research/NAFNet), REDS, width 64 | Shake | MIT |
| [Restormer](https://github.com/swz30/Restormer), defocus with one picture | Out of focus | MIT |

Tommy's limit, 2026-12-27: a photo with a heavily shaken face is not repaired, because the model guesses the eyes and the mouth.
