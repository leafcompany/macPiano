import XCTest
@testable import macPiano

final class ReleaseNotesTests: XCTestCase {
    typealias Block = ReleaseNotes.Block

    // The text of the GitHub release 1.1.0 Beta 1, word for word.
    private let beta1 = """
    <img width="1552" height="501" alt="Screenshot 2026-12-17 at 9 09 03 AM" src="https://github.com/user-attachments/assets/2459a6b6-4fcd-4b79-a4fa-fa1c6ca42945" />

    **Play the piano with your Mac's keyboard.** Free and open source.

    <details>
    <summary><b>What's new in 1.1.0</b> (click to expand)</summary>

    * **Faster response.** Notes play sooner after you press a key, so playing feels more like a real instrument.
    * **More notes on ISO and JIS keyboards.** macPiano recognizes your keyboard and turns its extra keys into piano keys. If it can't recognize it, it helps you identify it in seconds.
    * **Every keyboard remembered.** Give each keyboard you connect its own name and layout.
    * **Smarter chord names.** Play anything from a simple C to a huge jazz chord, and macPiano names it in clean notation, like C(9).
    * **Build chords with the sustain pedal.** Hold the pedal, play one note at a time, and watch the chord name grow.
    * **A small redesign.** The same simple look, now neater and better aligned.
    * **Quicker tips.** The harpsichord tip appears faster.
    * **A steadier window.** Long chord names no longer change its size.
    * **Open source under GPL-3.0.** Read the code, change it and share it.

    </details>

    ## What's inside
    * **Scale mode.** Pick a key and one of 41 scales, from major and minor to bebop.
    * **Touch Mode (beta).** Play with your fingers, on a MacBook Pro with PROLED XDR or on an iPad with Sidecar. (macOS 27 or later)
    * **Your own sounds.** Use Apple's built-in instruments, or load any .sf2 or .dls soundfont.
    * **A bigger keyboard than a real piano,** or switch to a real piano's 88 keys.
    * **Chord display** that names what you play in jazz notation.
    * **Sustain pedal, pitch bend, velocity and octave shift,** all from the keyboard.
    * **Transpose** to any key with one click per semitone.
    * **MIDI keyboard support.** Use macPiano as a synth.

    ## Install
    Requires macOS 15 or later, on Apple silicon or Intel.

    1. Download **macPiano.dmg** below and open it.
    2. Drag macPiano to Applications and open it.
    3. macPiano isn't notarized by Apple, because that requires a $99/year membership. If macOS blocks it, go to System Settings > Privacy & Security, scroll down and click **Open Anyway**. You only need to do this once.
    """

    func testBeta1Text() throws {
        let b = ReleaseNotes.blocks(from: beta1)
        XCTAssertEqual(b.count, 17)
        guard b.count == 17 else { return }
        guard case .image(let url, _) = b[0] else { return XCTFail("no picture") }
        XCTAssertEqual(url.absoluteString, "https://github.com/user-attachments/assets/2459a6b6-4fcd-4b79-a4fa-fa1c6ca42945")
        XCTAssertEqual(b[1], .paragraph("**Play the piano with your Mac's keyboard.** Free and open source."))
        guard case .details(let summary, let open, let inside) = b[2] else { return XCTFail("no section") }
        XCTAssertEqual(summary, "**What's new in 1.1.0** (click to expand)")
        XCTAssertFalse(open)
        XCTAssertEqual(inside.count, 9)
        XCTAssertEqual(inside.last, .item(depth: 0, marker: "•", text: "**Open source under GPL-3.0.** Read the code, change it and share it."))
        XCTAssertEqual(b[3], .heading(2, "What's inside"))
        XCTAssertEqual(b[12], .heading(2, "Install"))
        XCTAssertEqual(b[14], .item(depth: 0, marker: "1.", text: "Download **macPiano.dmg** below and open it."))
        XCTAssertFalse(String(describing: b).contains("<"))
    }

    func testMarkdown() {
        let b = ReleaseNotes.blocks(from: "## New\r\n\r\n- one\n  * two\n1. first\n2) second\nplain text\n#12 is fixed\n> quoted\n---\n- [x] done\n```swift\nlet a = <b>\n```\n1 < 2")
        XCTAssertEqual(b, [.heading(2, "New"), .item(depth: 0, marker: "•", text: "one"), .item(depth: 1, marker: "•", text: "two"),
                           .item(depth: 0, marker: "1.", text: "first"), .item(depth: 0, marker: "2.", text: "second"),
                           .paragraph("plain text"), .paragraph("#12 is fixed"), .quote("quoted"), .rule,
                           .item(depth: 0, marker: "•", text: "☑ done"), .code("let a = <b>"), .paragraph("1 < 2")])
        XCTAssertEqual(String(ReleaseNotes.attributed("Faster **sounds**").characters), "Faster sounds")
    }

    func testHTML() {
        XCTAssertEqual(ReleaseNotes.blocks(from: "<h2>New</h2><ul><li>a <strong>b</strong></li><li><a href=\"https://x.y/z\">c</a></li></ul>"),
                       [.heading(2, "New"), .item(depth: 0, marker: "•", text: "a **b**"), .item(depth: 0, marker: "•", text: "[c](https://x.y/z)")])
        XCTAssertEqual(ReleaseNotes.blocks(from: "one<br>two"), [.paragraph("one\u{2028}two")])
        XCTAssertEqual(ReleaseNotes.blocks(from: "a <blink>b</blink> <!-- hidden\nstill hidden -->c"), [.paragraph("a b c")])
        XCTAssertEqual(ReleaseNotes.blocks(from: "use `<details>` here"), [.paragraph("use `<details>` here")])
    }

    func testSections() {
        XCTAssertEqual(ReleaseNotes.blocks(from: "<details open><summary>A</summary>\n\ntext\n<details>\n<summary>B</summary>\nin\n</details>\n</details>\nafter"),
                       [.details(summary: "A", open: true, [.paragraph("text"), .details(summary: "B", open: false, [.paragraph("in")])]), .paragraph("after")])
        XCTAssertEqual(ReleaseNotes.blocks(from: "<details>\nnever closed"), [.details(summary: "Details", open: false, [.paragraph("never closed")])])
        XCTAssertEqual(ReleaseNotes.blocks(from: "</details></summary>text"), [.paragraph("text")])
        // Thousands of sections inside each other must not crash the app.
        XCTAssertFalse(ReleaseNotes.blocks(from: String(repeating: "<details>", count: 20_000) + "x").isEmpty)
    }

    func testPicturesOnlyFromGitHub() {
        func ok(_ s: String, redirect: Bool = false) -> Bool { ReleaseNotes.isAllowedImage(URL(string: s), redirect: redirect) }
        XCTAssertTrue(ok("https://github.com/user-attachments/assets/a"))
        XCTAssertTrue(ok("https://private-user-images.githubusercontent.com/a.png"))
        for bad in ["http://github.com/a.png", "https://example.com/a.png", "https://github.com.evil.com/a.png", "https://evilgithubusercontent.com/a.png",
                    "https://github.com@evil.com/a.png", "https://github.com:8080/a.png", "file:///etc/passwd", "a.png"] {
            XCTAssertFalse(ok(bad), bad)
            XCTAssertFalse(ok(bad, redirect: true), bad)
        }
        let storage = "https://github-production-user-asset-6210df.s3.amazonaws.com/1/a.png"
        XCTAssertTrue(ok(storage, redirect: true))
        XCTAssertFalse(ok(storage))
        XCTAssertFalse(ok("https://other.s3.amazonaws.com/a.png", redirect: true))
        XCTAssertEqual(ReleaseNotes.blocks(from: "![A picture](https://example.com/a.png)"), [.paragraph("A picture")])
    }

    func testOnlyWebLinks() {
        func link(_ s: String) -> URL? { ReleaseNotes.attributed(s).runs.compactMap(\.link).first }
        XCTAssertEqual(link("[a](https://x.y)")?.absoluteString, "https://x.y")
        XCTAssertNil(link("[a](file:///Applications)"))
        XCTAssertNil(link("[a](javascript:alert)"))
        XCTAssertNil(link("[a](x-apple.systempreferences:com.apple)"))
        XCTAssertEqual(ReleaseNotes.blocks(from: "<a href='file:///x'>a</a>"), [.paragraph("a")])
    }
}
