# Credits

Everything in this addon is original work, under the MIT licence in `LICENSE`: the scripts, the demo, the demo
head (built by `tools/make_demo_head.py`) and the icons.

Three outside works are named but not included:

- [Rhubarb Lip Sync](https://github.com/DanielSWolf/rhubarb-lip-sync) by Daniel Wolf (MIT), the program that
  turns a recording into the mouth cues `TalkingHead.say()` reads. You run it yourself.
- [MediaPipe](https://github.com/google-ai-edge/mediapipe) by Google (Apache 2.0): the Face Landmarker
  (`@mediapipe/tasks-vision` 1.2.3) and its face model, which `TalkingHeadMimic` has the browser load from
  jsDelivr and Google's model storage when the webcam starts.
- The [Characters - Fantasy Races Kit](https://quaternius.itch.io/characters-fantasy-races-kit) by Quaternius
  (Quaternius Asset License), the models the [face keys script](https://gist.github.com/kirbycope/ee700ae5eac55fd286347dc3e8a4cf0d) works on. You buy it yourself; none of
  its files are here.

The tests run on [GUT](https://github.com/bitwes/Gut) (MIT), fetched by `tools/pull_addons.py` and not committed.
