# macPiano

<img width="1552" height="501" alt="Screenshot 2026-12-17 at 9 08 53 AM" src="https://github.com/user-attachments/assets/d553252b-1ad2-4121-8084-5caebb4d1718" />

Play the piano with your Mac's keyboard. macPiano turns the keys you type on into piano keys, and also works with your mouse, trackpad, touch screen or a MIDI keyboard.

## Download

Get the latest version from [Releases](https://github.com/yosemitejazz/macPiano/releases).

Open the download and drag macPiano to Applications. If macOS says it can't check macPiano for malware, open **System Settings > Privacy & Security**, scroll down and click **Open Anyway**.

Requires macOS 15 or later. Runs on Apple silicon and Intel.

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
- MIDI keyboards work too: notes, velocity, pitch wheel, sustain pedal and program change.

## Features

<img width="700" height="191" alt="gif showing the macPiano Scale mode" src="https://github.com/user-attachments/assets/3cfca50e-d89f-4aa4-90f3-fe39f2df8a6e" />

- **Scale mode.** Pick a key and one of 41 scales, from major and minor to the bebop scales and Altered, and the keyboard plays only the notes of that scale, so you can't hit a wrong note. Search "jazz" to find the jazz scales.
- **Touch Mode.** Play with your fingers using macOS 27 touch, on a MacBook Pro with PROLED XDR or on an iPad with Sidecar.
- **Your own sounds.** Use Apple's built-in General MIDI instruments, or load any .sf2 or .dls soundfont and pick its instruments from a searchable list.
- **A bigger keyboard than a real piano**, or switch to a real piano's 88 keys.
- **Chord display** that names what you play in jazz chord notation.
- Sustain pedal, pitch bend, velocity, octave shift and transpose, all from the keyboard.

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

macPiano is free. If you enjoy it, you can support it on [Ko-fi](https://ko-fi.com/yosemitejazz).

Made by Leaf Company.
