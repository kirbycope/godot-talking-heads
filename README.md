![Preview](addons/talking_heads/assets/godot-talking-heads.png)

# Talking Heads for Godot 4.8+

Lip sync, expressions and blinks: a `TalkingHead` node that moves a character's mouth and eyelids with its shape keys, in time
with a recorded line from Rhubarb Lip Sync's cues or with how loud the voice is. Characters with the extra keys
can squint, raise a single eyebrow and look around. The camera can drive the face and skeleton locally on desktop
and web. Enable Webcam in the demo, or set `head.expression = "skeptical"` without a camera. For desktop capture
the demo expects Python 3.11 with Playwright and Chromium installed. Copy `addons/talking_heads/capture/` beside
the exported HTML or executable as `capture/`. See the addon guide for the optional OpenCV backend.

Play the demo in a browser at <https://timothycope.com/godot-talking-heads/>.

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
