# The models in the app

They run on the phone and are part of the app. The build fetches each file from a fixed revision and checks its SHA-256, see `build.gradle.kts`.

| File | What it does | Size | Licence | From |
| --- | --- | --- | --- | --- |
| `yunet.tflite` | Finds where faces are, so they are never cut or bent. It can't tell who anyone is | 0.3 MB | MIT and BSD 3-Clause | [YuNet](https://huggingface.co/litert-community/YuNet-Face-LiteRT) |
| `yolox.tflite` | Finds people, animals and vehicles, for cropping, and for how much a background may be blurred | 2.2 MB | Apache 2.0 | [YOLOX-Nano](https://huggingface.co/litert-community/yolox-nano-litert) |
| `nima.tflite` | Scores how good a photo looks | 6.4 MB | Apache 2.0 | [NIMA](https://huggingface.co/litert-community/NIMA-LiteRT) |
| `depth.tflite` | Tells how far away everything is, for blurring the background and for the bulge | 27.7 MB | Apache 2.0 | [Depth Anything V2 Small](https://huggingface.co/litert-community/depth-anything-v2-small). Only the small one has this licence |

The emulator test also runs them on a public domain portrait from NASA, which the build fetches and only puts in the test.

The licences cover the models. None of the pages says which photos they were trained on, which has to be looked into before the app goes to others. The licence texts are in the app, on the page *Licences* under *Log*. YuNet's author has published it under MIT in OpenCV Zoo and under BSD 3-Clause in libfacedetection, so both texts are there.
