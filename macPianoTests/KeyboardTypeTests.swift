import XCTest
import AppKit
@testable import macPiano

// Automatic keyboard detection, the saved answers and the steps of the Identify Your Keyboard window.
final class KeyboardTypeTests: XCTestCase {
    private func freshDefaults() -> UserDefaults { UserDefaults(suiteName: "macPianoTests." + UUID().uuidString)! }
    // Type numbers: 1 = ANSI, 2 = ISO, 3 = JIS, anything else unknown. Sender 100 + n comes from device n.
    private func make(_ d: UserDefaults, number: Int, _ list: @escaping () -> [ConnectedKeyboard] = { [KeyboardTypeTests.a] }) -> KeyboardTypes {
        KeyboardTypes(defaults: d, number: number, list: list, deviceOfSender: { $0 > 100 ? $0 - 100 : nil }, detect: { KeyboardType(rawValue: $0) })
    }
    private static let a = ConnectedKeyboard(id: "built-in", name: "MacBook's built-in", devices: [1])
    private static let b = ConnectedKeyboard(id: "046d:c31c", name: "USB Keyboard", devices: [2])
    private let a = KeyboardTypeTests.a, b = KeyboardTypeTests.b

    func testMacOSTypes() {
        XCTAssertEqual(KeyboardType.detect(40), .ansi)      // the three types the Keyboard Setup Assistant assigns
        XCTAssertEqual(KeyboardType.detect(41), .iso)
        XCTAssertEqual(KeyboardType.detect(42), .jis)
        XCTAssertEqual(KeyboardType.detect(92), .iso)       // Liz's MacBook
        XCTAssertNil(KeyboardType.detect(0))
        XCTAssertNil(KeyboardType.detect(1_000_000))
    }

    func testDetectedTypeGivesTheExtraKeys() {
        for (number, keys) in [(1, ExtraKeys.none), (2, .iso), (3, .jis)] {
            let k = make(freshDefaults(), number: number)
            XCTAssertEqual(k.extraKeys, keys)
            XCTAssertNil(k.pending)                          // known: no window
        }
    }

    func testEachKeyboardHasItsOwnType() {
        let d = freshDefaults()
        let k = make(d, number: 2) { [self] in [a, b] }
        XCTAssertEqual(k.activeID, a.id)
        k.keyPressed(sender: 102, number: 1)
        XCTAssertEqual(k.activeID, b.id)
        XCTAssertEqual(k.extraKeys, .none)
        k.setChoice(KeyboardType.jis.rawValue, of: b.id)
        XCTAssertEqual(k.extraKeys, .jis)
        k.keyPressed(sender: 101, number: 2)
        XCTAssertEqual(k.extraKeys, .iso)                    // the other one is still on Automatic
        XCTAssertEqual(k.choice(of: a.id), 0)
        let again = make(d, number: 2) { [self] in [a, b] }  // relaunch
        XCTAssertEqual(again.type(of: b.id), .jis)
        XCTAssertEqual(again.type(of: a.id), .iso)
    }

    func testSameTypeNumberIsToldApartBySender() {
        let k = make(freshDefaults(), number: 2) { [self] in [a, b] }
        k.setChoice(KeyboardType.ansi.rawValue, of: b.id)
        k.keyPressed(sender: 102, number: 2)
        XCTAssertEqual(k.extraKeys, .none)
        k.keyPressed(sender: 101, number: 2)
        XCTAssertEqual(k.extraKeys, .iso)
    }

    func testWithoutSenderTheTypeNumberDecides() {
        let k = make(freshDefaults(), number: 2) { [self] in [a, b] }
        k.keyPressed(sender: 102, number: 1)
        k.keyPressed(sender: 0, number: 2)
        XCTAssertEqual(k.activeID, a.id)
        k.keyPressed(sender: 0, number: 1)
        XCTAssertEqual(k.activeID, b.id)
        k.keyPressed(sender: 0, number: 55)                  // fits none: stays
        XCTAssertEqual(k.activeID, b.id)
        k.keyPressed(sender: 50, number: 2)                  // a sender that is not a listed keyboard
        XCTAssertEqual(k.activeID, a.id)
    }

    // The device number travels in the event itself.
    func testSenderOfAnEvent() {
        let e = CGEvent(keyboardEventSource: nil, virtualKey: 0, keyDown: true)!
        XCTAssertEqual(KeyInputPolicy.sender(of: e), 0)      // made by software: no device
        e.setIntegerValueField(CGEventField(rawValue: 87)!, value: 102)
        XCTAssertEqual(KeyInputPolicy.sender(of: e), 102)
    }

    func testReconnecting() {
        var list = [a, b]
        let k = make(freshDefaults(), number: 2) { list }
        k.keyPressed(sender: 102, number: 1)
        k.setChoice(KeyboardType.jis.rawValue, of: b.id)
        k.rename(b.id, to: "Desk")
        list = [a]
        k.refresh()
        XCTAssertEqual(k.activeID, a.id)
        XCTAssertEqual(k.extraKeys, .iso)
        list = [a, ConnectedKeyboard(id: b.id, name: b.name, devices: [9])]     // same keyboard, new device number
        k.refresh()
        k.keyPressed(sender: 109, number: 1)
        XCTAssertEqual(k.name(of: k.activeID), "Desk")
        XCTAssertEqual(k.extraKeys, .jis)
    }

    func testNames() {
        let d = freshDefaults()
        let k = make(d, number: 2) { [self] in [a, b] }
        XCTAssertEqual(k.name(of: b.id), "USB Keyboard")
        k.rename(b.id, to: "  Mine ")
        XCTAssertEqual(make(d, number: 2) { [self] in [a, b] }.name(of: b.id), "Mine")
        k.rename(b.id, to: " ")                              // empty: the default again
        XCTAssertEqual(k.name(of: b.id), "USB Keyboard")
        XCTAssertTrue(k.canRename(b.id))
    }

    func testBuiltInKeyboardKeepsItsName() {
        let d = freshDefaults()
        d.set([a.id: "Old name"], forKey: KeyboardTypes.namesKey)
        let k = make(d, number: 2)
        XCTAssertFalse(k.canRename(a.id))
        XCTAssertEqual(k.name(of: a.id), "MacBook's built-in")
        k.rename(a.id, to: "Mine")
        XCTAssertEqual(k.name(of: a.id), "MacBook's built-in")
    }

    // The maker number is different over USB (05AC) and Bluetooth (004C). Black and iMac-colored ones use the same IDs.
    func testRecentAppleKeyboardsOverUSBAndBluetooth() {
        let names = [0x0267: "Magic Keyboard", 0x026C: "Magic Keyboard with Numeric Keypad",
                     0x029C: "Magic Keyboard (2021)", 0x029A: "Magic Keyboard with Touch ID", 0x029F: "Magic Keyboard with Touch ID and Numeric Keypad",
                     0x0320: "Magic Keyboard (USB-C)", 0x0321: "Magic Keyboard with Touch ID (USB-C)",
                     0x0322: "Magic Keyboard with Touch ID and Numeric Keypad (USB-C)"]
        for vendor in [0x05AC, 0x004C] {
            for (id, name) in names {
                XCTAssertEqual(KeyboardList.defaultName(HIDKeyboardInfo(product: "Someone's keyboard", vendor: vendor, productID: id)), name)
            }
            for id in Array(0x022C...0x022E) + Array(0x0239...0x023B) + Array(0x0255...0x0257) {
                XCTAssertEqual(KeyboardList.defaultName(HIDKeyboardInfo(product: "x", vendor: vendor, productID: id)), "Apple Wireless Keyboard")
            }
        }
    }

    func testAppleModels() {
        for (ids, name) in [([0x021D, 0x021E, 0x021F], "Apple Keyboard"),
                            ([0x0220, 0x0221, 0x0222, 0x024F, 0x0250, 0x0251], "Apple Keyboard with Numeric Keypad"),
                            ([0x0208, 0x020A, 0x022C, 0x0239, 0x0257], "Apple Wireless Keyboard"),
                            ([0x0205], "Apple Pro Keyboard"),
                            ([0x0206, 0x020B, 0x020C, 0x020D], "Apple Keyboard (USB)")] {
            for id in ids { XCTAssertEqual(KeyboardList.appleModel(id), name) }
        }
        XCTAssertNil(KeyboardList.appleModel(0x0207))
        // A keyboard with a USB hub inside: only the keyboard is listed.
        let hub = HIDKeyboardInfo(product: "Hub in Apple Pro Keyboard", vendor: 0x5AC, productID: 0x1002, usb: true, isKeyboard: false, location: 5)
        let keyboard = HIDKeyboardInfo(product: "Apple Extended USB Keyboard", vendor: 0x5AC, productID: 0x0205, usb: true, location: 6)
        XCTAssertEqual(KeyboardList.keyboards([hub, keyboard]).map(\.name), ["Apple Pro Keyboard"])
    }

    func testDefaultNames() {
        func info(_ product: String, _ vendor: Int, _ id: Int, serial: String = "", builtIn: Bool = false, virtual: Bool = false, location: Int = 0) -> HIDKeyboardInfo {
            HIDKeyboardInfo(product: product, vendor: vendor, productID: id, serial: serial, builtIn: builtIn, virtual: virtual, location: location)
        }
        func names(_ d: [HIDKeyboardInfo]) -> [String] { KeyboardList.keyboards(d).map(\.name) }
        XCTAssertEqual(names([info("Someone's Keyboard", 0x4C, 0x0267), info("Apple Internal Keyboard / Trackpad", 0x5AC, 0x281, builtIn: true)]),
                       ["MacBook's built-in", "Magic Keyboard"])
        XCTAssertEqual(names([info("Magic Keyboard", 0x5AC, 0x029A)]), ["Magic Keyboard with Touch ID"])
        XCTAssertEqual(names([info("New Apple Keyboard", 0x5AC, 0x9999)]), ["New Apple Keyboard"])     // unknown model: macOS's name
        XCTAssertEqual(names([info("Not Apple", 0x1234, 0x0267)]), ["Not Apple"])
        XCTAssertEqual(names([info(" ", 0x1234, 1)]), ["Keyboard"])
        XCTAssertEqual(names([info("Gaming Mouse", 0x1234, 1), info("YubiKey", 0x1050, 1), info("Some Keyboard", 1, 1, virtual: true)]), [])
        // Two of the same model
        let twins = KeyboardList.keyboards([info("K", 1, 2, location: 20), info("K", 1, 2, location: 10)])
        XCTAssertEqual(twins.map(\.name), ["K", "K 2"])
        XCTAssertEqual(twins.map(\.id), ["0001:0002", "0001:0002#2"])
        XCTAssertEqual(KeyboardList.keyboards([info("K", 1, 2, serial: "S1"), info("K", 1, 2, serial: "S2")]).map(\.id), ["0001:0002:S1", "0001:0002:S2"])
    }

    // Liz's mechanical keyboard: two HID devices on one port, no serial number.
    func testOneKeyboardWithSeveralDevices() {
        func info(_ device: UInt64, location: Int, serial: String = "") -> HIDKeyboardInfo {
            HIDKeyboardInfo(product: "USB DEVICE", vendor: 0x0C45, productID: 0x5004, serial: serial, usb: true, location: location, device: device)
        }
        let one = KeyboardList.keyboards([info(8, location: 1114112), info(7, location: 1114112)])
        XCTAssertEqual(one, [ConnectedKeyboard(id: "0c45:5004", name: "USB Keyboard", devices: [7, 8])])
        let k = make(freshDefaults(), number: 2) { [self] in [a] + one }
        k.keyPressed(sender: 108, number: 1)                 // either device is the same keyboard
        XCTAssertEqual(k.activeID, "0c45:5004")
        k.keyPressed(sender: 101, number: 2)
        k.keyPressed(sender: 107, number: 1)
        XCTAssertEqual(k.activeID, "0c45:5004")
        let two = KeyboardList.keyboards([info(1, location: 10), info(2, location: 10), info(3, location: 20), info(4, location: 20)])
        XCTAssertEqual(two.map(\.name), ["USB Keyboard", "USB Keyboard 2"])
        XCTAssertEqual(KeyboardList.keyboards([info(1, location: 0, serial: "S"), info(2, location: 0, serial: "S")]).count, 1)
        XCTAssertEqual(KeyboardList.keyboards([info(1, location: 0), info(2, location: 0)]).count, 2)
        XCTAssertEqual(KeyboardList.keyboards([info(1, location: 99), info(2, location: 99)]).map(\.id), ["0c45:5004"])     // another port: same settings
    }

    func testThisMacHasAKeyboard() {
        XCTAssertEqual(Set(KeyboardList.connected().map(\.id)).count, KeyboardList.connected().count)
    }

    func testUnknownKeyboardAsksOnce() {
        let d = freshDefaults()
        let k = make(d, number: 77) { [self] in [a, b] }
        XCTAssertEqual(k.pending, a.id)
        XCTAssertEqual(k.extraKeys, .none)
        k.identify(.jis, id: a.id)
        XCTAssertNil(k.pending)
        XCTAssertEqual(k.extraKeys, .jis)
        XCTAssertEqual(k.choice(of: a.id), KeyboardType.jis.rawValue)        // the picker shows it
        k.setChoice(0, of: a.id)                                             // back to Automatic: the answer is still known
        let again = make(d, number: 77) { [self] in [a, b] }                 // relaunch
        XCTAssertNil(again.pending)
        XCTAssertEqual(again.extraKeys, .jis)
        again.keyPressed(sender: 102, number: 77)            // another unknown one, even with the same number, asks for itself
        XCTAssertEqual(again.pending, b.id)
        again.setChoice(KeyboardType.ansi.rawValue, of: b.id)                // a fixed choice: nothing to ask
        XCTAssertNil(again.pending)
    }

    func testNotNowMeansANSIAndIsRemembered() {
        let d = freshDefaults()
        make(d, number: 77).dismiss(id: a.id)
        let k = make(d, number: 77)
        XCTAssertNil(k.pending)
        XCTAssertEqual(k.type(of: a.id), .ansi)
        k.identify(.iso, id: a.id)
        k.dismiss(id: a.id)                                  // Not Now from Settings changes nothing
        XCTAssertEqual(k.type(of: a.id), .iso)
        let known = make(freshDefaults(), number: 2)
        known.dismiss(id: a.id)
        XCTAssertEqual(known.type(of: a.id), .iso)
        XCTAssertEqual(known.choice(of: a.id), 0)
    }

    func testIdentifyingAKnownKeyboard() {
        let k = make(freshDefaults(), number: 2)
        k.identify(.jis, id: a.id)
        XCTAssertEqual(k.choice(of: a.id), KeyboardType.jis.rawValue)
        k.identify(.iso, id: a.id)                           // same as macOS says: still the user's choice
        XCTAssertEqual(k.choice(of: a.id), KeyboardType.iso.rawValue)
    }

    func testSwappedISOKey() {
        let d = freshDefaults()
        make(d, number: 77).identify(.iso, id: a.id, isoKey: ExtraKeys.section)
        let k = make(d, number: 77)
        XCTAssertEqual(k.extraKeys, .isoSwapped)
        XCTAssertEqual(KeyMap.offset(for: 10, scale: nil, extra: k.extraKeys), -1)
        XCTAssertNil(KeyMap.offset(for: 50, scale: nil, extra: k.extraKeys))
        XCTAssertEqual(KeyMap.offset(for: 10, scale: Scale.find("major-ionian")!, extra: .isoSwapped), -1)
        XCTAssertEqual(KeyMap.scaleLabel(step: -1, extra: .isoSwapped), "`")
        k.identify(.iso, id: a.id, isoKey: ExtraKeys.grave)
        XCTAssertEqual(k.extraKeys, .iso)
    }

    // 1.0.7 had one type for every keyboard, and answers saved by type number.
    func testMigrationFrom107() {
        let d = freshDefaults()
        d.set(KeyboardType.jis.rawValue, forKey: KeyboardTypes.oldChoiceKey)
        var list = [a]
        let k = make(d, number: 2) { list }
        XCTAssertEqual(k.choice(of: a.id), KeyboardType.jis.rawValue)
        list = [a, b]
        k.refresh()
        XCTAssertEqual(k.choice(of: b.id), 0)                // a keyboard connected later starts on Automatic
        let old = freshDefaults()
        old.set(0, forKey: KeyboardTypes.oldChoiceKey)
        old.set(["77": KeyboardType.iso.rawValue], forKey: KeyboardTypes.answersKey)
        old.set(["77": Int(ExtraKeys.section)], forKey: KeyboardTypes.isoKeyKey)
        let unknown = make(old, number: 77)
        XCTAssertNil(unknown.pending)
        XCTAssertEqual(unknown.extraKeys, .isoSwapped)
    }

    func testOldTogglesMigrate() {
        XCTAssertEqual(KeyboardTypes.migrated(iso: false, jis: false, detected: nil), 0)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: false, detected: .iso), 0)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: false, detected: .ansi), KeyboardType.iso.rawValue)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: false, detected: nil), KeyboardType.iso.rawValue)
        XCTAssertEqual(KeyboardTypes.migrated(iso: false, jis: true, detected: .iso), KeyboardType.jis.rawValue)
        XCTAssertEqual(KeyboardTypes.migrated(iso: true, jis: true, detected: .iso), KeyboardType.jis.rawValue)
        let d = freshDefaults()
        d.set(true, forKey: "x.isoKeys")
        XCTAssertEqual(make(d, number: 1).extraKeys, .iso)
        d.set(false, forKey: "x.isoKeys")                    // only once
        XCTAssertEqual(make(d, number: 1).extraKeys, .iso)
    }

    func testRecognizedTypeIsOnTop() {
        var s = KeyboardIdentification()
        s.press(50, japanese: false)
        XCTAssertEqual(s.order, [.iso, .ansi, .jis])
        s.selection = .jis                                   // clicking a row does not move it
        XCTAssertEqual(s.order, [.iso, .ansi, .jis])
        s.back()
        s.press(6, japanese: false)
        XCTAssertEqual(s.order, [.ansi, .iso, .jis])
        s.back()
        s.press(6, japanese: true)
        XCTAssertEqual(s.order, [.jis, .ansi, .iso])
        s.chooseManually(current: .iso)
        XCTAssertEqual(s.order, [.iso, .ansi, .jis])
    }

    func testKeyPresses() {
        for code in [50, 10] as [UInt16] {
            var s = KeyboardIdentification()
            s.press(code, japanese: true)
            XCTAssertEqual(s.step, .confirm)
            XCTAssertEqual(s.selection, .iso)
            XCTAssertEqual(s.isoKey, code)
        }
        var s = KeyboardIdentification()
        s.press(0, japanese: false)                          // A: wrong key, keeps listening
        XCTAssertEqual(s.step, .retry)
        XCTAssertTrue(s.listens)
        s.press(6, japanese: false)
        XCTAssertEqual(s.step, .confirm)
        XCTAssertEqual(s.selection, .ansi)
        s.press(50, japanese: false)                         // only the first press counts
        XCTAssertEqual(s.selection, .ansi)
        s.back()
        XCTAssertEqual(s.step, .press)
        s.press(6, japanese: true)
        XCTAssertEqual(s.selection, .jis)
        s.chooseManually(current: .iso)
        XCTAssertEqual(s.step, .choose)
        XCTAssertEqual(s.selection, .iso)
        XCTAssertNil(s.isoKey)
    }
}
