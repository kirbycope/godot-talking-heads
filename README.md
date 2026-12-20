![Preview](addons/talking_heads/assets/godot-talking-heads.png)

# Talking Heads for Godot 4.8+

Lip sync, expressions and blinks: a `TalkingHead` node that moves a character's mouth and eyelids with its shape keys, in time
with a recorded line from Rhubarb Lip Sync's cues or with how loud the voice is. Characters with the extra keys
can squint, raise a single eyebrow and look around. The camera can drive the face and skeleton locally on desktop
and web. Enable Webcam in the demo, or set `head.expression = "skeptical"` without a camera. For desktop capture
the demo expects Python 3.11 with Playwright and Chromium installed. Copy `addons/talking_heads/capture/` beside
the desktop executable. See the addon guide for the optional OpenCV backend.

## Run the web demo locally

With a built copy, run `python tools/serve_web.py`. It opens the demo on a free loopback port. Leave the
terminal open until you finish, then press Ctrl+C. The browser runs Godot and the tracker locally.
Opening `index.html` directly from disk will not work.

1. Face forward, then switch on **Webcam (face)** and grant camera access. The first face sets the
   neutral head angle. Toggle the webcam off and on to reset it. The microphone is independent.
2. Turn, wink, raise a brow, smile, make an O, or stick out your tongue. The tip follows visible
   motion past your lower lip. Opening your jaw alone adds no extension. The tongue starts
   broad and narrows as it stretches. Depth, bend and twist are estimates from color and
   position. Use even light so the tracker can distinguish the tip from lips and shadows.
3. To try it without a camera, choose `tongueOut` or `tongueLeft` under **Hold a shape**.
   Choose **Nothing** to release it. Use landscape on small screens.

To rebuild, install Godot 4.8 and matching web templates, open the project to finish importing,
and export **Web** to `build/index.html`. The preset includes the `talking_heads_capture` feature.
The addon writes the camera worker, local model, WebAssembly and license files to `build/capture/`.
Serve the whole `build/` directory together over localhost or HTTPS. The Pages workflow builds
the same preset for <https://timothycope.com/godot-talking-heads/>.

After export, run `python tools/web_smoke_test.py` with Playwright and Chromium installed.
It uses a generated blank video stream to check the webcam switch and worker without device access.

**[Read the full documentation](addons/talking_heads/README.md)**, which ships with the addon so it is there
however you installed it.

## This repository

It uses the layout the [Godot Asset Library](https://docs.godotengine.org/en/stable/community/asset_library/submitting_to_assetlib.html) expects, so it is both the addon and a
project you can open and edit it in:

```
project.godot          the demo project, which is this repository
addons/talking_heads/  the addon itself
addons/gut/            the test runner
```

`addons/gut/` is not committed: `python tools/pull_addons.py` fetches it after cloning, pinned to the commit in
`tools/addons.lock.json`, and CI runs the same pull before the tests.

## Running the tests

```powershell
python tools/pull_addons.py
& 'C:\Godot\godot.exe' --headless --path . --import
& 'C:\Godot\godot.exe' --headless --audio-driver Dummy --path . -s addons/gut/gut_cmdln.gd -gconfig=res://.gutconfig.json -gexit
python -m unittest tools/test_addon_common.py tools/test_texture_import_policy.py
```

`.github/workflows/gut-tests.yml` runs them on every push and pull request, and `pages.yml` exports the demo to
GitHub Pages.

## Licence

MIT. See [CREDITS](addons/talking_heads/CREDITS.md) for third-party licenses.
