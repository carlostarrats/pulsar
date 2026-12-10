# Pulsar

A tiny teleprompter for macOS that follows your voice.

Paste in what you want to say, press start, and talk. Words dim as you say
them and the text moves up on its own. Make the window as small as you like
and park it above your video call — it floats over other windows.

- **Follows you, not the script word for word.** Extra words, fillers and
  small rewordings are fine; it catches up when you get back to the script.
- **Ignores the other person on the call.** The mic runs through Apple's
  voice processing (the same echo cancellation call apps use), which removes
  whatever your Mac is playing. Headphones make this airtight.
- **On-device and silent.** Speech is recognized on your Mac with Apple's
  Speech framework. Pulsar never plays a sound.
- **Up to 5 scripts**, as tabs down the left side (⌘1–⌘5). Right-click a tab
  to delete it.

## Controls

| | |
|---|---|
| **▶ start / space** | start or stop listening |
| **edit / done** | paste or change the script |
| **◎ recenter** | scroll back to where you are |
| **A− / A+** | text size |
| **click a word** | jump there |
| **← / →** | nudge one word |

## Build

Needs macOS 14+ and Xcode (or the Command Line Tools).

```bash
./build.sh          # builds Pulsar.app in this folder
open Pulsar.app
```

The first time you press start, macOS asks for Microphone and Speech
Recognition access. `build.sh` signs with your Apple Development certificate
if you have one, so macOS remembers that permission across rebuilds; without
one it falls back to ad-hoc signing, which may ask again after a rebuild.

```bash
./test.sh                     # checks the speech tracker against simulated speech
swift icon/make-icon.swift    # regenerates the icon
```

## How tracking works

Every time the recognizer updates, Pulsar takes the last ten words it heard
and aligns them against the next stretch of the script, like a fuzzy diff
(`Tracking.swift`). Extra spoken words cost little, skipped script words cost
a bit more, and moving further ahead needs more matching words — so one
common word can't send the highlight leaping, and ad-libs don't derail it.
The highlight then glides to the new spot a word at a time.

## License

MIT
