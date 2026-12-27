"""Runs one of the app's models: see.py model.tflite question answer [question answer ...]

The question and the answer are raw 32-bit numbers, which Main.kt writes and reads
with the app's own code. Needs `pip install ai-edge-litert numpy`.
"""
import sys

import numpy as np
from ai_edge_litert.interpreter import Interpreter

model = Interpreter(model_path=sys.argv[1])
model.allocate_tensors()
question = model.get_input_details()[0]
for asked, answered in zip(sys.argv[2::2], sys.argv[3::2]):
    model.set_tensor(question["index"], np.fromfile(asked, np.float32).reshape(question["shape"]))
    model.invoke()
    np.concatenate([model.get_tensor(o["index"]).ravel() for o in model.get_output_details()]).astype(np.float32).tofile(answered)
