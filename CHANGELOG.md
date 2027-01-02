# Changelog

Every change in macPiano that you can see or hear. The short version is in the [release notes](https://github.com/leafcompany/macPiano/releases).

## 1.1.0

### New
- **Updates:** macPiano downloads, checks and installs new versions, then reopens. Settings > General sets how often it checks: when macPiano opens (default), every day, every week or never. A check contacts GitHub, only to look for a new version.
- **Release notes** show pictures, lists, links and folding sections in the update window.
- **Extra keys on ISO and JIS keyboards:** on ISO, ` plays the B below, ] plays F♯ and \ plays G. On JIS, [ plays F♯ and ] plays G. With a scale on, the extra keys follow the scale.
- **Keyboard detection:** macPiano recognizes ANSI, ISO and JIS keyboards. If it can't, a small window helps you identify yours.
- **Settings for each keyboard:** every connected keyboard has its own type, and you can rename all of them except the built-in one.
- **Bend styles:** Automatic, Linear Bend, String Bend and Natural Bend. Automatic picks one for each instrument.
- **Bend speed** has eight steps, from slow to almost instant.
- **Stereo:** acoustic pianos, church organ, mallets, string ensembles and brass sections are spread out from left to right. Electric pianos move from side to side.
- **High piano notes** ring on softly after you let go, from F♯5 up, on acoustic pianos and the Electric Grand. This is on purpose: the highest strings of a real piano have no dampers. You can turn it off in Settings > Flags.
- **Settings > Flags** has switches to turn these off: Disable stereo sounds, Disable ringing high notes and Disable stereo vibrato. The Flags page appears after you open the About window once.

### Changed
- **Less delay** between pressing a key and hearing the note, also for chords.
- **Chord names:** added notes are in parentheses, like C(9). Very large chords take their lowest note as the root, and all 12 notes together have a name.
- **Chords with the sustain pedal:** notes that still ring count for the chord name.
- **Pitch bend** starts and ends more softly. Notes you play after letting go of the bend are in tune at once. Holding 1 and 2 together gives the middle.
- **Main window:** the header is in three groups, and the instrument picker and the chord box have the same width. The chord box and the switches have the same gray as the buttons (macOS 26 or later).
- **Window size:** new default and minimum sizes, which adapt to smaller screens.
- **Octave range** shows the real last note, also with a scale on or with extra keys.
- **Settings:** Audio & MIDI is now General, and Experimental is now Flags.
- **The MIDI status line** is hidden by default. You can show it in Settings > General.
- **Touch Mode** is only shown on macOS 27 or later.
- **The harpsichord tip** appears faster.
- **The About window** has no title text.
- **License:** macPiano is open source under GPL-3.0.

### Fixed
- On macOS 15, the symbols of the octave and Transpose buttons were drawn outside the buttons.
- Long chord names changed the size of the window.
- The same chord could have a different name after reopening macPiano.
- A soundfont that was missing when macPiano opened was forgotten. Now it comes back when the file is there again.

### Security
- The 1.1.0 betas used a version of Sparkle, the part that installs updates, with a security problem (GHSA-x8vx-9cjg-vr2f). This version uses Sparkle 2.11.2, which fixes it. macPiano 1.0.0 doesn't contain Sparkle.

### Known problems
- The acoustic pianos of the GeneralUser GS soundfont can crash macPiano.

## 1.0.0
The first release.
