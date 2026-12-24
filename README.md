# oneUI for iOS

**oneUI for iOS — an independent project based on Andarium / Kernarium. This is not Samsung software.** It contains no Samsung code, image or font, and is not affiliated with, endorsed by or supported by Samsung. "One UI" is a trademark of Samsung; it is named here only to say what the original home screen of this project is inspired by.

It is an unofficial modified version of [Andarium 1.3 (20)](https://github.com/imxieyi/Kernarium), which runs Android 17 on an iPhone. Its authors have not reviewed it and do not support it. (The app was first named Orbe, a name some files keep.)

- `ios/`: the sources of the iPhone program and its build scripts. Changes from the original: `ios/changes.patch`, `ios/NOTICE.txt` and `ios/NOTICE-program.txt`.
- `tools/aot/`: prepares more of Android's own files for the iPhone's chip with Kernarium's rewriter, and tests them on a real Apple chip with Kernarium's own test.
- `android/compiled/`: this project's home screen and Android's own keyboard (AOSP, Apache License 2.0), compiled by Android's compiler. The preparation starts from them.
- This repository holds no Android image and no installable app. GitHub leaves the compiled program in the branch `program` and the test's results in the branch `test-results`.
- State: work in progress, not yet tested on an iPhone.
- License: GPL-2.0-or-later, see `LICENSE` and `ios/source/LICENSES`; the files under `android/` are under the Apache License 2.0. There is no warranty.
