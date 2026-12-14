# image_embedder.tflite

MediaPipe image embedder, MobileNetV3-small, float32
(https://storage.googleapis.com/mediapipe-models/image_embedder/mobilenet_v3_small/float32/latest/mobilenet_v3_small.tflite),
licensed Apache-2.0 by Google. Used on the phone only, by
lib/services/visual_match.dart, to compare component photos with reference
photos of known models. Input 224x224 RGB in -1..1, output 1024 numbers.
