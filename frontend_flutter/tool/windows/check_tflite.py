"""CI check: the bundled TensorFlow Lite runtime loads and runs the app's
photo-matching model (assets/models/image_embedder.tflite) on Windows.

Usage: python check_tflite.py <libtensorflowlite_c-win.dll> <model.tflite>
"""
import ctypes
import sys

dll_path, model_path = sys.argv[1], sys.argv[2]
tfl = ctypes.CDLL(dll_path)
P = ctypes.c_void_p
tfl.TfLiteVersion.restype = ctypes.c_char_p
tfl.TfLiteModelCreateFromFile.restype = P
tfl.TfLiteModelCreateFromFile.argtypes = [ctypes.c_char_p]
tfl.TfLiteInterpreterOptionsCreate.restype = P
tfl.TfLiteInterpreterCreate.restype = P
tfl.TfLiteInterpreterCreate.argtypes = [P, P]
tfl.TfLiteInterpreterAllocateTensors.argtypes = [P]
tfl.TfLiteInterpreterInvoke.argtypes = [P]
tfl.TfLiteInterpreterGetInputTensor.restype = P
tfl.TfLiteInterpreterGetInputTensor.argtypes = [P, ctypes.c_int32]
tfl.TfLiteInterpreterGetOutputTensor.restype = P
tfl.TfLiteInterpreterGetOutputTensor.argtypes = [P, ctypes.c_int32]
tfl.TfLiteTensorByteSize.restype = ctypes.c_size_t
tfl.TfLiteTensorByteSize.argtypes = [P]
tfl.TfLiteTensorCopyFromBuffer.argtypes = [P, P, ctypes.c_size_t]
tfl.TfLiteTensorCopyToBuffer.argtypes = [P, P, ctypes.c_size_t]

print("TensorFlow Lite runtime", tfl.TfLiteVersion().decode())
model = tfl.TfLiteModelCreateFromFile(model_path.encode())
assert model, "model did not load"
interp = tfl.TfLiteInterpreterCreate(model, tfl.TfLiteInterpreterOptionsCreate())
assert interp, "interpreter not created (unsupported op?)"
assert tfl.TfLiteInterpreterAllocateTensors(interp) == 0, "AllocateTensors failed"
inp = tfl.TfLiteInterpreterGetInputTensor(interp, 0)
n_in = tfl.TfLiteTensorByteSize(inp)
buf = (ctypes.c_ubyte * n_in)(*([0] * n_in))
assert tfl.TfLiteTensorCopyFromBuffer(inp, buf, n_in) == 0
assert tfl.TfLiteInterpreterInvoke(interp) == 0, "Invoke failed"
out = tfl.TfLiteInterpreterGetOutputTensor(interp, 0)
n_out = tfl.TfLiteTensorByteSize(out)
res = (ctypes.c_float * (n_out // 4))()
assert tfl.TfLiteTensorCopyToBuffer(out, res, n_out) == 0
print(f"Model ran: input {n_in} bytes, output {n_out // 4} values")
assert n_out // 4 == 1024, "expected a 1024-value fingerprint"
