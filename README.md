# macPiano

<img width="1552" height="501" alt="Screenshot 2026-12-17 at 9 08 53 AM" src="https://github.com/user-attachments/assets/d553252b-1ad2-4121-8084-5caebb4d1718" />

**Play the piano with your Mac's keyboard.** Free and open source.

macPiano turns the keys you type on into piano keys. It also works with your mouse, trackpad, touch screen or a MIDI keyboard.

## What's inside

<img width="700" height="191" alt="gif showing the macPiano Scale mode" src="https://github.com/user-attachments/assets/3cfca50e-d89f-4aa4-90f3-fe39f2df8a6e" />

- **Scale mode.** Pick a key and one of 41 scales, from major and minor to bebop, and the keyboard plays only the notes of that scale, so you can't hit a wrong note.
- **Touch Mode (beta).** Play with your fingers, on a MacBook Pro with PROLED XDR or on an iPad with Sidecar. (macOS 27 or later)
- **Your own sounds.** Use Apple's built-in instruments, or load any .sf2 or .dls soundfont and pick its instruments from a searchable list.
- **A bigger keyboard than a real piano,** or switch to a real piano's 88 keys.
- **Chord display** that names what you play in jazz notation.
- **Sustain pedal, pitch bend, velocity and octave shift,** all from the keyboard.
- **Transpose** to any key with one click per semitone.
- **MIDI keyboard support.** Use macPiano as a synth, with notes, velocity, pitch wheel, sustain pedal and program change.

## Install

Requires macOS 15 or later, on Apple silicon or Intel.

1. Download **macPiano.dmg** from [Releases](https://github.com/leafcompany/macPiano/releases) and open it.
2. Drag macPiano to Applications and open it.
3. macPiano isn't notarized by Apple, because that requires a $99/year membership. If macOS blocks it, go to **System Settings > Privacy & Security**, scroll down and click **Open Anyway**. You only need to do this once.

## Play

The keys follow Logic Pro's Musical Typing layout:

| Key | Does |
| --- | --- |
| A W S E D F T G Y H U J K O L P ; ' | Notes, from C up to the F an octave above |
| Z / X | Octave down / up |
| C / V | Velocity down / up |
| 1 / 2 | Pitch bend down / up (hold) |
| Space or Tab | Sustain pedal (hold) |
| ⌘. | Reset Input (releases every note) |
| ⌘, | Settings |

- Click and drag across the keys for a glissando. Velocity follows where you click on the key.
- The Sustain switch locks the pedal down.

## Build

You need a Mac with macOS 15 or later and Xcode 26 or later.

1. Clone the repository:

   ```sh
   git clone https://github.com/leafcompany/macPiano.git
   cd macPiano
   ```

2. Open `macPiano.xcodeproj` in Xcode and press ⌘R to build and run. Or, from Terminal, build the Release version and open it:

   ```sh
   Scripts/run.sh
   ```

3. To run the tests, press ⌘U in Xcode, or run:

   ```sh
   xcodebuild -project macPiano.xcodeproj -scheme macPiano -destination 'platform=macOS' test
   ```

If you change `project.yml` or add or remove source files, regenerate the Xcode project with [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), then run:

```sh
Scripts/generate-project.sh
```

## Support

macPiano is free and open source. If you enjoy it, you can support it on [Ko-fi](https://ko-fi.com/yosemitejazz).

## License

The macPiano source code is licensed under the [GNU General Public License v3.0](LICENSE). You can use, study, change and share it. If you share your own version, share its source code under the same license.

Copyright © 2026 Leaf Company.

The names and artwork are not part of that license. macPiano™ and Leaf Company.™ are trademarks of Leaf Company. The names, logos, app icon and banners (in `assets`, `dmg` and the app's asset catalog) are all rights reserved. If you publish your own version, give it a different name, icon and logo.

Mac, MacBook Pro, macOS, iPad, Logic Pro and Xcode are trademarks of Apple Inc., registered in the U.S. and other countries and regions. macPiano is not affiliated with or endorsed by Apple.

Made by Leaf Company.
