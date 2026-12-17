# Core ML model goes here

Download **DepthAnythingV2SmallF16.mlpackage** from Apple's Core ML models on Hugging Face
(`apple/coreml-depth-anything-v2-small`) and put it in this folder, then run `xcodegen generate`.

It is ~50 MB, so it is not committed to git (see .gitignore).
The app still builds and runs without it; only the Depth pop-out shows a "model not found" message.
