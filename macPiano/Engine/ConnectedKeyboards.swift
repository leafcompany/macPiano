import Foundation
import IOKit
import IOKit.hid

// A computer keyboard that is connected now. id is the same when it is connected again.
struct ConnectedKeyboard: Equatable, Identifiable {
    let id: String
    let name: String                 // default name, unique among the connected keyboards
    var devices: Set<UInt64> = []    // registry numbers of its HID devices, only valid while it is connected
}

// What the IO registry says about one HID device. Reading it needs no permission (key input is never read here).
struct HIDKeyboardInfo: Equatable {
    var product = ""
    var vendor = 0
    var productID = 0
    var serial = ""
    var usb = false
    var builtIn = false
    var virtual = false
    var isKeyboard = true            // it reports a keyboard (usage page 1, usage 6)
    var location = 0
    var device: UInt64 = 0
}

enum KeyboardList {
    static let builtInID = "built-in"
    static let builtInName = "MacBook's built-in"
    private static let apple = [0x05AC, 0x004C]      // Apple over USB, over Bluetooth
    private static let yubico = 0x1050               // security keys that type codes, not keyboards

    // Apple keyboards whose model is certain. Others keep the name macOS gives.
    static func appleModel(_ productID: Int) -> String? {
        switch productID {
        case 0x0267: return "Magic Keyboard"
        case 0x026C: return "Magic Keyboard with Numeric Keypad"
        case 0x029C: return "Magic Keyboard (2021)"
        case 0x029A: return "Magic Keyboard with Touch ID"
        case 0x029F: return "Magic Keyboard with Touch ID and Numeric Keypad"
        case 0x0320: return "Magic Keyboard (USB-C)"
        case 0x0321: return "Magic Keyboard with Touch ID (USB-C)"
        case 0x0322: return "Magic Keyboard with Touch ID and Numeric Keypad (USB-C)"
        case 0x021D...0x021F: return "Apple Keyboard"                                        // aluminum, compact
        case 0x0220...0x0222, 0x024F...0x0251: return "Apple Keyboard with Numeric Keypad"   // aluminum
        case 0x0205: return "Apple Pro Keyboard"                                             // read from Liz's own (M7803)
        // Another version of it or the white Apple Keyboard (2003): not confirmed which.
        case 0x0206, 0x020B...0x020D: return "Apple Keyboard (USB)"
        case 0x0208...0x020A, 0x022C...0x022E, 0x0239...0x023B, 0x0255...0x0257: return "Apple Wireless Keyboard"
        default: return nil
        }
    }

    static func defaultName(_ d: HIDKeyboardInfo) -> String {
        if d.builtIn { return builtInName }
        if apple.contains(d.vendor), let model = appleModel(d.productID) { return model }
        let name = d.product.trimmingCharacters(in: .whitespacesAndNewlines)
        // The manufacturer is no help here: such keyboards name the maker of their chip (Liz's says SONiX), not the brand.
        let generic = ["", "usb device", "usb keyboard", "hid device", "hid keyboard", "usb hid keyboard", "hid keyboard device", "keyboard"]
        if generic.contains(name.lowercased()) { return d.usb ? "USB Keyboard" : "Keyboard" }
        return name
    }

    // Mice, headsets and security keys can also report a keyboard. Only the clear cases are left out.
    static func isRealKeyboard(_ d: HIDKeyboardInfo) -> Bool {
        if !d.isKeyboard || d.virtual || d.vendor == yubico { return false }
        let name = d.product.lowercased()
        if name.contains("keyboard") { return true }
        return !["mouse", "trackpad", "headset", "headphone"].contains { name.contains($0) }
    }

    // One keyboard can report itself as several HID devices (normal keys, all keys at once, ...): same model on the
    // same port. Without a port or a serial number there is no way to know, so those stay separate.
    private static func sameKeyboard(_ a: HIDKeyboardInfo, _ b: HIDKeyboardInfo) -> Bool {
        if a.builtIn || b.builtIn { return a.builtIn && b.builtIn }
        return a.vendor == b.vendor && a.productID == b.productID && a.serial == b.serial && a.location == b.location
            && (a.location != 0 || !a.serial.isEmpty)
    }

    // The built-in keyboard first. Two of the same model get a number at the end, in the id only if they have no
    // (or the same) serial number.
    static func keyboards(_ devices: [HIDKeyboardInfo]) -> [ConnectedKeyboard] {
        let sorted = devices.filter(isRealKeyboard).sorted {
            if $0.builtIn != $1.builtIn { return $0.builtIn }
            return ($0.vendor, $0.productID, $0.location, $0.serial, $0.device) < ($1.vendor, $1.productID, $1.location, $1.serial, $1.device)
        }
        var groups: [[HIDKeyboardInfo]] = []
        for d in sorted {
            if let last = groups.last?.first, sameKeyboard(last, d) { groups[groups.count - 1].append(d) } else { groups.append([d]) }
        }
        var ids: [String: Int] = [:], names: [String: Int] = [:]
        func unique(_ s: String, _ seen: inout [String: Int], _ separator: String) -> String {
            seen[s, default: 0] += 1
            return seen[s]! == 1 ? s : s + separator + String(seen[s]!)
        }
        return groups.map { group in
            let d = group[0]
            var id = builtInID
            if !d.builtIn {
                id = String(format: "%04x:%04x", d.vendor, d.productID)
                if !d.serial.isEmpty { id += ":" + d.serial }
            }
            return ConnectedKeyboard(id: unique(id, &ids, "#"), name: unique(defaultName(d), &names, " "), devices: Set(group.map(\.device)))
        }
    }

    static func connected() -> [ConnectedKeyboard] {
        var iterator: io_iterator_t = 0
        guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching(kIOHIDDeviceKey), &iterator) == KERN_SUCCESS else { return [] }
        defer { IOObjectRelease(iterator) }
        var devices: [HIDKeyboardInfo] = []
        while case let service = IOIteratorNext(iterator), service != 0 {
            devices.append(info(service))
            IOObjectRelease(service)
        }
        return keyboards(devices)
    }

    private static func info(_ service: io_service_t) -> HIDKeyboardInfo {
        func value(_ key: String) -> Any? { IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() }
        func number(_ key: String) -> Int { (value(key) as? NSNumber)?.intValue ?? 0 }
        let usages = value(kIOHIDDeviceUsagePairsKey) as? [[String: Any]] ?? []
        let keyboard = usages.contains {
            ($0[kIOHIDDeviceUsagePageKey] as? Int) == kHIDPage_GenericDesktop && ($0[kIOHIDDeviceUsageKey] as? Int) == kHIDUsage_GD_Keyboard
        }
        return HIDKeyboardInfo(product: value(kIOHIDProductKey) as? String ?? "", vendor: number(kIOHIDVendorIDKey), productID: number(kIOHIDProductIDKey),
                               serial: value(kIOHIDSerialNumberKey) as? String ?? "",
                               usb: value(kIOHIDTransportKey) as? String == "USB", builtIn: number(kIOHIDBuiltInKey) != 0,
                               virtual: number("HIDVirtualDevice") != 0, isKeyboard: keyboard, location: number(kIOHIDLocationIDKey),
                               device: registryID(service))
    }
    private static func registryID(_ service: io_registry_entry_t) -> UInt64 {
        var id: UInt64 = 0
        IORegistryEntryGetRegistryEntryID(service, &id)
        return id
    }

    // The HID device behind the sender number of an event (the sender is a driver on top of the device).
    static func device(ofSender sender: UInt64) -> UInt64? {
        var entry = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(sender))
        while entry != 0 {
            if IOObjectConformsTo(entry, kIOHIDDeviceKey) != 0 {
                defer { IOObjectRelease(entry) }
                return registryID(entry)
            }
            var parent: io_registry_entry_t = 0
            let found = IORegistryEntryGetParentEntry(entry, kIOServicePlane, &parent) == KERN_SUCCESS
            IOObjectRelease(entry)
            entry = found ? parent : 0
        }
        return nil
    }
}

// Calls back on the main queue when a HID device is connected or disconnected. Lives as long as the app.
final class KeyboardWatcher {
    private var port: IONotificationPortRef?
    private var iterators: [io_iterator_t] = []
    private let changed: () -> Void
    private var scheduled = false

    init(changed: @escaping () -> Void) {
        self.changed = changed
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        self.port = port
        IONotificationPortSetDispatchQueue(port, .main)
        let me = Unmanaged.passUnretained(self).toOpaque()
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            IOServiceAddMatchingNotification(port, kind, IOServiceMatching(kIOHIDDeviceKey), { context, iterator in
                KeyboardWatcher.drain(iterator)
                Unmanaged<KeyboardWatcher>.fromOpaque(context!).takeUnretainedValue().notify()
            }, me, &iterator)
            KeyboardWatcher.drain(iterator)          // arms the notification
            iterators.append(iterator)
        }
    }
    deinit {
        iterators.forEach { IOObjectRelease($0) }
        if let port = port { IONotificationPortDestroy(port) }
    }
    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }
    // One keyboard is several HID devices: wait until they are all there.
    private func notify() {
        if scheduled { return }
        scheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.scheduled = false
            self?.changed()
        }
    }
}
