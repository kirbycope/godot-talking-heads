# Credits

The original scripts, demo, head and icons are MIT licensed. The head is built by `tools/make_demo_head.py`.

## Local tracking files

Google and MediaPipe contributors, Apache 2.0, in `capture/mediapipe/` with LICENSE and NOTICE.
The browser runtime and WASM come from [Tasks Vision 1.5.0](https://www.npmjs.com/package/@mediapipe/tasks-vision/v/1.5.0).
The [Holistic float16 v1 model](https://storage.googleapis.com/mediapipe-models/holistic_landmarker/holistic_landmarker/float16/1/holistic_landmarker.task)
is stored as `holistic.bin`.

## External tools and assets

- [Rhubarb Lip Sync](https://github.com/DanielSWolf/rhubarb-lip-sync) by Daniel Wolf (MIT), the program that
  turns a recording into the mouth cues `TalkingHead.say()` reads. You run it yourself.
- The desktop adapter uses [Playwright](https://playwright.dev/python/) by Microsoft or
  [OpenCV](https://opencv.org/) and [MediaPipe](https://github.com/google-ai-edge/mediapipe), all Apache 2.0.
- The [Characters - Fantasy Races Kit](https://quaternius.itch.io/characters-fantasy-races-kit) by Quaternius
  (Quaternius Asset License), the models the [face keys script](https://gist.github.com/kirbycope/ee700ae5eac55fd286347dc3e8a4cf0d) works on. You buy it yourself; none of
  its files are here.

The tests run on [GUT](https://github.com/bitwes/Gut) (MIT), fetched by `tools/pull_addons.py` and not committed.
