import SwiftUI

struct BendControl: View {
    @ObservedObject var piano: PianoEngine
    @ObservedObject var bend: BendState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Pitch bend (1 / 2)").font(.caption).foregroundColor(.secondary)
            Slider(value: Binding(get: { bend.value }, set: { piano.setBend($0) }), in: -1...1, onEditingChanged: { editing in
                if !editing { piano.setBendTarget(0) }
            })
            .frame(minWidth: 130, idealWidth: 190, maxWidth: 240)
            .frame(height: 24)
            // At an end the whole native slider stretches a little (its thumb can't be changed on its own). Never flatter: that
            // looked like the top and bottom of the thumb were cut off.
            .scaleEffect(x: 1 + 0.015 * abs(bend.squish), y: 1, anchor: bend.squish < 0 ? .trailing : .leading)
            .accessibilityLabel("Pitch bend")
            .accessibilityValue(String(format: "%+.1f semitones", bend.value * Double(piano.bendRange)))
        }
    }
}

struct VelocityBox: View {
    @ObservedObject var levels: LevelState

    var body: some View {
        let locked = levels.velocityLocked
        VStack(alignment: .leading, spacing: 6) {
            // Locked (Harpsichord): the slider keeps its value but is disabled and dimmed; the caption stays the slider's own value.
            Text("Velocity (C / V): " + String(levels.velocity)).font(.caption).foregroundColor(.secondary)
                .opacity(locked ? 0.5 : 1)
                .help(locked ? VelocityPolicy.tooltip : "")
            Slider(value: Binding(get: { Double(levels.velocity) }, set: { levels.velocity = Int($0.rounded()) }), in: 1...127)
                .frame(minWidth: 90, idealWidth: 130, maxWidth: 180)
                .frame(height: 24)
                .disabled(locked)
                .help(locked ? VelocityPolicy.tooltip : "")
                .accessibilityLabel("Velocity")
                .accessibilityValue(locked ? String(levels.velocity) + ", locked at 120" : String(levels.velocity))
        }
        .help(locked ? VelocityPolicy.tooltip : "")
    }
}

struct VolumeBox: View {
    let piano: PianoEngine
    @ObservedObject var levels: LevelState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Volume").font(.caption).foregroundColor(.secondary)
            Slider(value: Binding(get: { levels.volume }, set: { piano.setVolume($0) }), in: 0...1)
                .frame(minWidth: 80, idealWidth: 110, maxWidth: 150)
                .frame(height: 24)
                .accessibilityLabel("Volume")
                .accessibilityValue(String(Int(levels.volume * 100)) + " percent")
        }
    }
}

// The gray of a native bordered button (macOS 26 and later), for the chord box and the tray of the lock switches.
// The system draws it as two layers, a system fill and 3% white or black. One color with the same strength is rounded
// differently on screen and comes out one step off. See-through, so it follows the wallpaper tint like the buttons.
struct NativeButtonFill: View {
    let cornerRadius: CGFloat
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            shape.fill(Color(nsColor: .tertiarySystemFill))
            shape.fill((colorScheme == .dark ? Color.white : .black).opacity(0.03))
        }
    }
}

// Shows the chord being played, like the display in Logic Pro.
struct ChordBox: View {
    static let width: CGFloat = 240   // the instrument picker above it has the same width
    @ObservedObject var piano: PianoEngine
    let notes: NoteState   // not observed here, see ChordNameText

    var body: some View {
        VStack(spacing: 2) {
            // The hidden line gives the box its size and the name is only laid over it. So the box, and the window's minimum
            // height, stay the same for every chord, and a new name doesn't make macOS lay out the whole window again.
            Text("-").frame(maxWidth: .infinity).hidden()
                .overlay { ChordNameText(piano: piano, notes: notes) }
                .font(.system(size: 26, weight: .medium, design: .rounded))
            Text("Chord").font(.system(size: 10, weight: .semibold)).foregroundColor(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(width: ChordBox.width)
        .background(NativeButtonFill(cornerRadius: 6))   // corners of the native buttons
    }
}

private struct ChordNameText: View {
    @ObservedObject var piano: PianoEngine
    @ObservedObject var notes: NoteState

    var body: some View {
        let chord = piano.chordName(of: notes.shownPitches)
        Text(chord ?? "-").lineLimit(1).minimumScaleFactor(0.3)   // 0.3: the longest name fits at the minimum window width
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Chord")
            .accessibilityValue(chord ?? "none")
    }
}
