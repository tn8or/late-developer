# The models in the app

They run on the phone and are part of the app. The build fetches each file from a fixed revision and checks its SHA-256, see `build.gradle.kts`. Only `who.tflite` is in the repo, in `src/main/assets/models`.

| File | What it does | Size | Licence | From |
| --- | --- | --- | --- | --- |
| `yunet.tflite` | Finds where faces are, so they are never cut or bent. It can't tell who anyone is | 0.3 MB | MIT and BSD 3-Clause | [YuNet](https://huggingface.co/litert-community/YuNet-Face-LiteRT) |
| `yolox.tflite` | Finds people, animals and vehicles, for cropping, and for how much a background may be blurred | 2.2 MB | Apache 2.0 | [YOLOX-Nano](https://huggingface.co/litert-community/yolox-nano-litert) |
| `nima.tflite` | Scores how good a photo looks | 6.4 MB | Apache 2.0 | [NIMA](https://huggingface.co/litert-community/NIMA-LiteRT) |
| `depth.tflite` | Tells how far away everything is, for blurring the background and for the bulge | 27.7 MB | Apache 2.0 | [Depth Anything V2 Small](https://huggingface.co/litert-community/depth-anything-v2-small). Only the small one has this licence |
| `sface.tflite` | Tells people apart, and only when the user has turned recognition on | 38.5 MB | Apache 2.0 | [SFace](https://huggingface.co/czrcbl/sface-mediapipe), from OpenCV Zoo |
| `who.tflite` | Tells animals apart, and only when the user has turned recognition on | 23 MB | Apache 2.0 | [DINOv2 small for animal identification](https://huggingface.co/AvitoTech/DINO-v2-small-for-animal-identification) by Avito, made smaller by us |

`who.tflite` was converted with LiteRT Torch and its weights stored as whole numbers, from 88 MB to 23. On 592 photos of dogs the small one was as good at telling them apart as the original. It takes a picture of 224 by 224 in RGB from 0 to 255 and answers with 384 numbers.

The emulator test also runs them on a portrait and a cat, see below.

The licences cover the models. None of the pages says which photos they were trained on, which has to be looked into before the app goes to others. The licence texts are in the app, on the page *Licences* under *Log*. YuNet's author has published it under MIT in OpenCV Zoo and under BSD 3-Clause in libfacedetection, so both texts are there.

## Pictures for the tests

`portrait.jpg` is a portrait from NASA, in the public domain, and `cat.jpg` is a cat, given to the public domain (CC0). Both come from [scikit-image](https://github.com/scikit-image/scikit-image/tree/v0.25.0/skimage/data) and are the same files as in `LateDeveloperTests/`. They are kept here because the server was busy so often that the tests failed.
