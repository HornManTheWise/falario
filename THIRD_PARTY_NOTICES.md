# Third-party notices

Falario is free software under the GNU General Public License v3.0 (`LICENSE`). Its source code is at <https://github.com/HornManTheWise/falario>.

The app links the static macOS libraries of [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) 1.13.8, which include the components below. The exact versions and sources are those pinned in the [`cmake` folder of sherpa-onnx 1.13.8](https://github.com/k2-fsa/sherpa-onnx/tree/v1.13.8/cmake); each project's own licence text and copyright notices apply.

| Component | Licence |
|---|---|
| [sherpa-onnx](https://github.com/k2-fsa/sherpa-onnx) | Apache-2.0 |
| [ONNX Runtime](https://github.com/microsoft/onnxruntime) | MIT |
| [eSpeak NG](https://github.com/espeak-ng/espeak-ng) | GPL-3.0-or-later |
| [piper-phonemize](https://github.com/rhasspy/piper-phonemize) | MIT |
| [kaldi-native-fbank](https://github.com/csukuangfj/kaldi-native-fbank) | Apache-2.0 |
| [kaldi-decoder](https://github.com/k2-fsa/kaldi-decoder) | Apache-2.0 |
| [kaldifst](https://github.com/k2-fsa/kaldifst) and [OpenFst](https://www.openfst.org) | Apache-2.0 |
| [KISS FFT](https://github.com/mborgerding/kissfft) | BSD-3-Clause |
| [Eigen](https://eigen.tuxfamily.org) | MPL-2.0 |
| [simple-sentencepiece](https://github.com/pkufool/simple-sentencepiece) | Apache-2.0 |
| [JSON for Modern C++](https://github.com/nlohmann/json) | MIT |
| [hclust-cpp](https://github.com/csukuangfj/hclust-cpp) (fastcluster) | BSD-2-Clause |

In-app updates use [Sparkle](https://github.com/sparkle-project/Sparkle) 2.11.1 (MIT; its [licence file](https://github.com/sparkle-project/Sparkle/blob/2.11.1/LICENSE) also covers the external code it includes, such as bsdiff and ed25519).

The [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) voice model (Apache-2.0 according to its model card) is not part of the app: Falario downloads it from the sherpa-onnx releases only when you ask for it.
