![Preview](./assets/godot-talking-heads.png)

# Talking Heads

Lip sync and expressions for Godot 4.8. A `TalkingHead` node moves a character's mouth with its shape keys
(blend shapes, in Godot): in time with a recorded line, from the mouth shapes
[Rhubarb Lip Sync](https://github.com/DanielSWolf/rhubarb-lip-sync) works out for it, or with how loud the
voice is when there is nothing prepared. A smile or frown goes on top, any one shape can be held, and the eyes
blink by themselves every few seconds. In a web export, `TalkingHeadMimic` makes the head copy the person at the
computer instead: their face from the webcam, their voice from the microphone.

It is a script, not an animation. You call `say()` and it sets the shape keys every frame.

## Playing the demo

The demo runs in a browser at <https://timothycope.com/godot-talking-heads/>. A GitHub Action exports it on every
push to `main` and hands it straight to Pages, so the export itself is never committed.

**Say a line** plays a line with its cues, **Babble** plays one without, **Blink** blinks, the **Mood** slider
smiles and frowns, and **Hold a shape** keeps any one of the shapes on (`eyeBlinkLeft` is a wink). The head also
blinks by itself. Under **Copy me**, **Webcam** and **Microphone** make it copy you; your browser asks first. The voice is a hum the demo makes from the cues, so it needs
no recording.

## Installing

Copy `addons/talking_heads/` into your project's `addons/` folder, or fetch it with the `pull_addons.py` script
the other addons use:

```json
{ "name": "talking_heads", "repo": "https://github.com/kirbycope/godot-talking-heads.git", "ref": "main" }
```

Enabling the plugin only puts **TalkingHead** in the Create New Node dialog; the class works without it.

## What a model needs

Shape keys with these names, on any mesh of the character. Every mesh with any of them is driven.

| Keys | What they are |
| --- | --- |
| `viseme_PP`, `viseme_FF`, `viseme_TH`, `viseme_DD`, `viseme_kk`, `viseme_CH`, `viseme_SS`, `viseme_nn`, `viseme_RR`, `viseme_aa`, `viseme_E`, `viseme_I`, `viseme_O`, `viseme_U` | Mouth shapes for speech: the Oculus/Meta viseme set many avatar and lip sync tools use. Its rest pose, `viseme_sil`, is the mesh itself. |
| `jawOpen`, `mouthSmile`, `mouthFrown`, `mouthPucker` | Expressions. |
| `eyeBlinkLeft`, `eyeBlinkRight` | Each eye closed: the character's own left and right, under the ARKit names. |

A missing key is skipped, so a model with fewer still works for the ones it has. A beard, a separate mouth or
separate eyelids move with the face when they carry the keys that move them.

For the Quaternius Fantasy Races Kit, which has none, `tools/quaternius_face_keys.py` adds them; see below.

## Using it

Add a **TalkingHead** beside the character's model, under the same parent, and an `AudioStreamPlayer3D` for
the voice at head height on the `Voice` bus. Point the TalkingHead's **Voice** at it.

```
Character (CharacterBody3D)
├── Model           the character, with the shape keys
├── Voice           AudioStreamPlayer3D, bus "Voice"
└── TalkingHead     voice = ../Voice
```

It finds the face under its parent when the game starts. If the character changes model while playing,
connect the character's `child_entered_tree` signal to the TalkingHead's `find_face_in` method, and it takes
the face of each model as it is put on, keeping the current one for anything without a face.

### Saying a line with Rhubarb Lip Sync

Rhubarb (MIT, a separate program, not part of this addon) reads a WAV or Ogg recording and writes the mouth
shapes as TSV, one `time<TAB>shape` per line. Give it the line's text with `-d` for better results:

```
rhubarb -f tsv -d hello.txt -o hello.tsv hello.wav
```

Then say the line with its cues:

```gdscript
var head: TalkingHead = $Character/TalkingHead
head.say(preload("res://voice/hello.ogg"), FileAccess.get_file_as_string("res://voice/hello.tsv"))
```

Rhubarb's shapes become visemes: A `viseme_PP`, B `viseme_kk`, C `viseme_E`, D `viseme_aa`, E `viseme_O`,
F `viseme_U`, G `viseme_FF`, H `viseme_nn`, and X the rest pose.

### Saying a line by loudness

With no cues, `head.say(stream)`, or any other player on the `Voice` bus, the jaw opens with how loud the bus is.
It needs no preparation but only flaps open and shut. When the game starts the TalkingHead makes the bus if the
project has none of that name, and puts an `AudioEffectSpectrumAnalyzer` on it if it has none, so nothing has to
be added to the bus layout.

### Mood and held shapes

`head.mood = 1.0` smiles, `-1.0` frowns, `0.0` is neutral. `head.hold = &"mouthPucker"` keeps that shape on
until it is set back to `&""`. Both show in the editor too, and both sit on top of the talking.

### Blinking

While the game runs (not in the editor) the head blinks every `blink_every` seconds, picked at random between
its two values, each blink taking `blink_length`. `head.blink()` blinks now; `blinks = false` stops it blinking
by itself. A blink closes the eyes over anything held, so `hold = &"eyeBlinkLeft"` is a wink that still blinks
the other eye.

### Copying the person at the computer (web exports)

`TalkingHeadMimic` makes a TalkingHead copy whoever is in front of the webcam: their jaw, smile, frown, pucker,
rounded lips and blinks. With the camera off, or when it cannot see a face, the microphone's loudness opens the
jaw instead. Add one, point its **Head** at the TalkingHead, and start it from a button:

```gdscript
func _on_copy_me_pressed() -> void:
	$Mimic.start(true, true)    # camera, microphone
```

- It works in web exports only. Elsewhere `start()` reports `"unsupported"` through `status_changed`.
- The browser does the work. The page loads Google's MediaPipe Face Landmarker (Apache 2.0, version 1.2.3, from
  jsDelivr, with its face model from Google) the first time the camera starts, and reads the microphone with Web
  Audio. Nothing is recorded or sent anywhere; the camera and microphone stay in the page.
- Browsers allow the camera and microphone only on a secure page (HTTPS, or localhost), ask the person first, and
  only ask in answer to a click or key press, so call `start()` from one.
- It copies like a mirror: closing your left eye closes the head's right, across from it. Set `mirror` off to
  match sides instead.
- `status_changed(camera, microphone)` reports each as `off`, `starting`, `on`, `denied`, `error` or
  `unsupported`. `stop()` turns both off.
- While it follows a face the head does not blink by itself or take its mood; a held shape still goes on top.

A webcam reads a face more faintly than it moves, so the head's keys are scaled up: `jaw_gain` and `smile_gain`,
and an eye counts as shut from a blink score of `blink_shut` (0.5) and open below `blink_open` (0.2). Tune them
if the head does too little or too much.

`TalkingHead.track(face)` is what it calls, and anything else that can read a face can call it too: a dictionary
of the keys above, each from 0 to 1, followed for as long as new ones keep coming (`track_timeout`).

### Animating the keys yourself

The shape keys are ordinary properties, so an `AnimationPlayer` can key them with a **Blend Shape** track on the
mesh, for a cutscene or an emote. Leave the TalkingHead out of that character, or it will set them back.

## Properties

| Property | Default | What it does |
| --- | --- | --- |
| `voice` | none | The `AudioStreamPlayer3D` that `say()` plays on. |
| `listen_bus` | `Voice` | The bus whose loudness opens the jaw when there are no cues. Blank turns it off. |
| `mood` | `0.0` | From -1 (frown) to 1 (smile). |
| `hold` | blank | A shape kept on at full strength. |
| `speed` | `25.0` | How quickly the mouth reaches each new shape. |
| `quiet_db`, `loud_db` | `-45`, `-12` | The loudness at which the jaw is shut and fully open. |
| `blinks` | `true` | Blinks by itself while the game runs. |
| `blink_every` | `(2, 6)` | The shortest and longest wait between blinks, in seconds. |
| `blink_length` | `0.15` | How long a blink takes, in seconds. |
| `track_timeout` | `0.5` | Seconds a face given to `track()` is followed after the last one. |

When the game starts the TalkingHead puts its voice on the `listen_bus` and has it play as a stream rather than a
sample. Both are for web exports: those play samples by default, and effects (the spectrum analyzer the loudness
comes from) do not run on samples; and they can start a scene's voice on Master whatever bus the scene names.

## Multiplayer

Each peer moves its own copy of a face from the audio it plays, so a line said on every peer moves the mouth on
every peer. `mood` and `hold` are not synced; set them on each peer, for example from an RPC. Each peer blinks
on its own random timing, which nobody can tell apart from blinking together.

## Quaternius Fantasy Races Kit

`tools/quaternius_face_keys.py` adds every key above to the
[Characters - Fantasy Races Kit](https://quaternius.itch.io/characters-fantasy-races-kit) models. The kit's
licence lets you use its models in games but not hand them out as assets, so the addon carries the script and not
the models: buy the kit, put its GLBs in your project, and run it with Blender 5.2:

```
blender -b --python addons/talking_heads/tools/quaternius_face_keys.py -- "Characters - Fantasy Races Kit/Elf_Female.glb"
```

The heads already have a mouth, with the lips meeting at the front and a sealed cavity behind them, so the script
opens it with a jaw turning on a hinge, and builds the other shapes from the corners moving and the lips pushing
forward. A beard or hair by the mouth gets the same keys. Teeth modelled as separate pieces, the orcs' tusks,
belong to whichever jaw their buried root sits in: the lower one's turn with the jaw as one rigid piece, and no lip
shape moves them, so the lips slide over them. Every eye sits in a socket with the same rim of vertices,
so the script closes it by turning each lid about the line through the eye's corners, over the eyeball, until the
lids meet. A GLB that already has some of the keys gains only the ones it lacks, so to re-key one after the script changes,
run it on the kit's original GLB rather than on a keyed one. The shapes are added to the GLB as morph targets and
nothing else in the file changes. How far each body's lips run is measured in the script's `MOUTHS` table, for
the kit's November 2026 release; a newer release may need it measured again. `--report` prints what it found and
changes nothing.

## Privacy

The webcam and microphone are only used after the person allows them and only while `TalkingHeadMimic` is
running. The face model runs in their browser; no image, sound or reading leaves the page.

## Example resources

| File | What it is | What uses it |
| --- | --- | --- |
| `assets/demo_head.glb` | The demo's head: a head, eyes, a mouth mesh with the mouth keys and an eyelid mesh with the blinks. Made by `tools/make_demo_head.py`; run that with Blender 5.2 to change it. | `scenes/demo/demo.tscn`, and the tests. |

It is an example only. A game brings its own characters.

## Tests

`tests/` runs on GUT: `test_talking_head.gd` the node, `test_mimic.gd` the mimic's mapping and tracking,
`test_demo.gd` the demo and its head,
`test_editor_plugin.gd` the plugin, and `test_texture_import_policy.gd` the texture import settings.
