# Enlarging small and zoomed photos

A trial for the level "Hold kameraet stille" (LATE-76). It isn't part of the apps.

`enlarge.py` reads photos from a folder and puts a sheet for each in another: as it is, after the model, and with `--apple` also after Apple's own super resolution (macOS 26). The photos stay on the computer.

1. The real size is the file's size divided by the zoom in the file (`DigitalZoomRatio`). At 2,048 px or more on the longer side the photo is left alone. `--zoom` tries another zoom, since a phone can crop the sensor without saying so in that field.
2. The photo is shrunk to its real size and enlarged by the model, at most three times.
3. The result is made true to the photo: shrunk again it must be the same photo, and what differs is put back. The model may only add what the photo can't say.
4. A face less than 48 real pixels across keeps the look it had, because the model starts to draw someone else.

It also prints `detail`: how steeply detail falls off above what a photo with that much zoom could hold. On public photos nearly all sharp ones were above -4 and nearly all zoomed ones below. `wander` is how far the model went from the photo before step 3.

| Model | Size | Licence |
| --- | --- | --- |
| [Real-ESRGAN](https://github.com/xinntao/Real-ESRGAN), general x4v3 | 4.9 MB, half in 16-bit | BSD-3-Clause |
| [YuNet](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet), only to find faces in this trial | 0.2 MB | MIT |
