<p align="center">
  <img src="icon/icon.png" width="160" alt="Pulsar app icon">
</p>

<h1 align="center">Pulsar</h1>

<p align="center">A small teleprompter for macOS that listens and keeps your place as you talk.</p>

![Pulsar following along: words already said are dimmed, the next word is highlighted](docs/screenshot.png)

## Why

Some people know exactly what they want to say until they start saying it.
Mid-sentence, the thread slips: you lose your place, wander, or freeze, and
it's hardest in the moments that matter, like interviews and video calls.

Pulsar is for that. Write down the points you want to make, the way you'd
say them. Then talk. Pulsar follows along and quietly keeps your place, so a
glance is enough to find where you are and what comes next. It's a nudge to
keep your ideas in order, not a script you have to read word for word.

## What it does

- **Follows your voice.** Words dim as you say them, the next word is
  highlighted, and the text moves up on its own. Nothing to scroll or click.
- **Lets you say it your own way.** Extra words, fillers, and small rewordings
  are fine; it catches up when you get back to your notes. Skip a line and it
  finds you.
- **Ignores the other person on the call.** The mic goes through Apple's
  voice processing (the same echo cancellation call apps use), which removes
  what your Mac is playing. Headphones make this airtight.
- **Stays out of the way.** A black window with white monospace text that
  floats above other windows. Shrink it to a few lines and park it right above
  your camera.
- **Private and silent.** Speech is recognized on your Mac whenever macOS
  supports on-device recognition for your language (English does on current
  Macs), so nothing leaves your computer. Pulsar never makes a sound.
- **Or step through it yourself.** Choose *Step through lines* in the ⚙ menu
  and ↑/↓ move the highlight a line at a time. The mic is off in this mode, so it only moves
  when you do.
- **Up to five scripts**, as numbered tabs in the top bar, so you can keep
  one per conversation.
- **One thin bar.** Everything sits in a single row above the text: what
  Pulsar is doing, your tabs, and start / edit / ⚙ settings. Keep the window
  just a few lines tall.

## Controls

| | |
|---|---|
| **▶ start** or **space** | start or stop listening (voice mode) |
| **edit** / **done** or **⌘E** | paste in or change the text |
| **⚙** | mode (follow my voice / step through lines), text size, and more |
| **← / →** | move one word back or forward (voice mode) |
| **↑ / ↓** | move one line back or forward (line mode) |
| **click a word** | jump there (in line mode, to its line) |
| **◎ back to current line** or **⌘L** | appears when you've scrolled away; takes you back |
| **⌘= / ⌘−** | text size |
| **1 – 5**, **⌘1 – ⌘5** | switch tabs |
| **+** | new tab (up to 5) |
| **right-click a tab** | delete it |

The ⚙ options are also in the menu bar under **View**.

## Install

Pulsar is built from source. You need macOS 14 or later and Xcode (or the
Command Line Tools).

```bash
git clone https://github.com/carlostarrats/pulsar.git
cd pulsar
./install.sh
```

`install.sh` builds Pulsar, puts it in your Applications folder (replacing
any older copy), and opens it. Run it again any time to update; your scripts
and settings are kept. To keep Pulsar in the Dock, right-click its icon and
choose **Options → Keep in Dock**.

The first time you press start, macOS asks for Microphone and Speech
Recognition access. The build is signed with your Apple Development
certificate if you have one, so macOS remembers that permission across
updates. Without one it uses ad-hoc signing, which may ask again after an
update.

## How tracking works

Each time the recognizer updates, Pulsar takes the last ten words it heard and
aligns them against the next stretch of your text, like a fuzzy diff
([`Tracking.swift`](Tracking.swift)). Extra spoken words cost a little, skipped
words cost a bit more, and jumping further ahead needs more matching words, so
one common word can't send the highlight leaping. The highlight then glides to
the new spot a word at a time.

## Development

```bash
./build.sh                    # builds dist/Pulsar.app without installing
./test.sh                     # checks the tracker against simulated speech
swift icon/make-icon.swift    # regenerates the app icon
```

## License

MIT
