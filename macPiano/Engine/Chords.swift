import Foundation

// Names the chord formed by a set of MIDI notes, in jazz chord notation
// (maj7 as a triangle or as "maj7", half-diminished as o-slash, diminished as a degree sign,
// alterations with flat and sharp signs, slash chords for inversions).
// Liz's rules (1.0.5): never "add": added notes go in one pair of parentheses together with the alterations, naturals first
// (C(9), Cm(9), C(9,11,♭9)); a very complicated chord takes its lowest note as the root; all 12 notes are
// CΔ13(11,♭9,♯9,♯11,♭13,♯13).
enum ChordNamer {
    private static func glyph(_ v: UInt32) -> String {
        return String(Character(UnicodeScalar(v)!))
    }
    static let delta = glyph(0x394)
    private static let flat = glyph(0x266D)
    private static let sharp = glyph(0x266F)
    private static let dimSign = glyph(0xB0)
    private static let halfDim = glyph(0xF8)

    // "Very complicated": more different notes than a full 13th chord has (7). Such a chord is always named from its
    // lowest note. Eight notes always include a 2nd, 3rd or 4th above the lowest one, so there is always a name.
    static let complicated = 8

    // major7Style: 0 = triangle (CΔ7), 1 = letters (Cmaj7)
    static func name(notes: [Int], major7Style: Int, sharps: Bool = false) -> String? {
        let rootNames = NoteNames.pitchClasses(sharps: sharps)
        let pcs = Set(notes.map { (($0 % 12) + 12) % 12 })
        if pcs.count < 3 { return nil }
        guard let lowest = notes.min() else { return nil }
        let bass = ((lowest % 12) + 12) % 12
        if pcs.count >= complicated, let d = describe(Set(pcs.map { ($0 - bass + 12) % 12 }), major7Style) {
            return rootNames[bass] + d.text
        }
        // Candidate roots from the lowest sounding note up, so equally good readings always go to the lower root.
        var roots: [Int] = []
        for n in notes.sorted() {
            let pc = ((n % 12) + 12) % 12
            if !roots.contains(pc) { roots.append(pc) }
        }
        var best: (text: String, cost: Double)? = nil
        for root in roots {
            let intervals = Set(pcs.map { ($0 - root + 12) % 12 })
            guard let d = describe(intervals, major7Style) else { continue }
            // Between equally good slash chords the one without added notes wins (A♭7♭9/C, not E♭°7(11)/C).
            let cost = d.cost + (root == bass ? 0 : 1.5 + (d.hasAdds ? 0.01 : 0))
            if best == nil || cost < best!.cost {
                best = (rootNames[root] + d.text + (root == bass ? "" : "/" + rootNames[bass]), cost)
            }
        }
        return best?.text
    }

    // Describes the chord as seen from one candidate root. Lower cost = simpler, more likely reading.
    private static func describe(_ iv: Set<Int>, _ style: Int) -> (text: String, cost: Double, hasAdds: Bool)? {
        var left = iv
        left.remove(0)
        func take(_ i: Int) -> Bool {
            if left.contains(i) {
                left.remove(i)
                return true
            }
            return false
        }
        var cost = 0.0

        let major3 = iv.contains(4)
        let minor3 = iv.contains(3) && !major3
        let sus4 = !major3 && !iv.contains(3) && iv.contains(5)
        let sus2 = !major3 && !iv.contains(3) && !sus4 && iv.contains(2)
        let susb2 = !major3 && !iv.contains(3) && !sus4 && !sus2 && iv.contains(1) && iv.contains(7)
        if !major3 && !minor3 && !sus4 && !sus2 && !susb2 { return nil }
        if major3 {
            _ = take(4)
        } else if minor3 {
            _ = take(3)
        } else if sus4 {
            _ = take(5)
        } else if susb2 {
            _ = take(1)
        } else {
            _ = take(2)
        }

        let p5 = take(7)
        var flat5 = false
        var sharp5 = false
        if !p5 && (major3 || minor3) {
            if take(6) {
                flat5 = true
            } else if major3 && take(8) {
                sharp5 = true
            }
        }

        let maj7 = take(11)
        let min7 = !maj7 && take(10)
        var dim7 = false
        var six = false
        if !maj7 && !min7 {
            if minor3 && flat5 && iv.contains(9) {
                dim7 = take(9)
            } else if iv.contains(9) {
                six = take(9)
            }
        }
        let seventh = maj7 || min7

        let flat9 = take(1)
        let nat9 = take(2)
        let sharp9 = major3 && take(3)
        let nat11 = take(5)
        let sharp11 = p5 && take(6)
        let flat13 = p5 && take(8)
        let nat13 = seventh && take(9)

        let halfDimChord = min7 && minor3 && flat5
        let special = dim7 || halfDimChord
        var symbol = ""
        var adds: [String] = []    // natural notes the symbol does not say: always in parentheses
        var alts: [String] = []

        if dim7 {
            symbol = dimSign + "7"
        } else if halfDimChord {
            symbol = halfDim + "7"
        } else if seventh {
            var number = "7"
            if nat13 {
                number = "13"
                cost += 1.0
            } else if nat11 {
                number = "11"
                cost += 1.0
            } else if nat9 {
                number = "9"
                cost += 0.5
            }
            let plus = sharp5 ? "+" : ""
            if maj7 {
                if minor3 {
                    if style == 0 {
                        symbol = "m" + delta + number
                    } else {
                        symbol = "m(maj" + number + ")"
                    }
                } else {
                    if style == 0 {
                        symbol = plus + delta + number
                    } else {
                        symbol = plus + "maj" + number
                    }
                }
            } else {
                symbol = plus + (minor3 ? "m" : "") + number
            }
        } else {
            if minor3 && flat5 {
                symbol = dimSign
            } else if sharp5 {
                symbol = "+"
            } else if minor3 {
                symbol = "m"
            }
            if six {
                symbol += "6"
                cost += 0.5
                if nat9 {
                    symbol += "/9"
                    cost += 0.7
                }
            } else if nat9 {
                adds.append("9")
                cost += 0.7
            }
            if nat11 {
                adds.append("11")
                cost += 0.9
            }
        }

        if special {
            if nat9 { adds.append("9") }
            if nat11 { adds.append("11") }
            if nat13 { adds.append("13") }
            cost += Double(adds.count)
        }
        if !p5 && !flat5 && !sharp5 && !seventh && !special && nat11 { cost += 1.0 }
        if six && (sus4 || sus2) { cost += 2.5 }
        if sus4 {
            symbol += "sus4"
            cost += 0.3
        } else if sus2 {
            symbol += "sus2"
            cost += 0.3
        } else if susb2 {
            symbol += "sus(" + flat + "2)"
            cost += 0.8
        }

        if flat9 { alts.append(flat + "9") }
        if sharp9 { alts.append(sharp + "9") }
        if flat5 && !special && !(minor3 && !seventh) { alts.append(flat + "5") }
        if sharp11 || left.contains(6) { alts.append(sharp + "11") }
        if flat13 || left.contains(8) { alts.append(flat + "13") }
        if left.contains(10) { alts.append(sharp + "13") }     // a minor 7th next to the major 7th
        if sharp5 && seventh && !maj7 && !min7 { alts.append(sharp + "5") }

        let isDominant = min7 && major3
        var altCount = 0
        if flat9 { altCount += 1 }
        if sharp9 { altCount += 1 }
        if flat5 || sharp11 { altCount += 1 }
        if flat13 || sharp5 { altCount += 1 }

        var altText = ""
        cost += isDominant && altCount >= 3 ? 1.5 : Double(alts.count - left.count)
        if isDominant && altCount >= 3 && !nat9 && !nat11 && !nat13 {
            symbol = "7alt"
        } else {
            // A 13th chord on a major third does not imply the 11th: say so when the extra notes are listed anyway.
            if major3 && nat13 && nat11 && !special && !alts.isEmpty { adds.append("11") }
            if adds.isEmpty && alts.count == 1 && (seventh || special) {
                altText = alts[0]
            } else if !(adds + alts).isEmpty {
                altText = "(" + (adds + alts).joined(separator: ",") + ")"
            }
        }
        cost += Double(left.count) * 3.0
        return (symbol + altText, cost, !adds.isEmpty)
    }
}
