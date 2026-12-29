import XCTest
@testable import macPiano

final class UpdatesTests: XCTestCase {
    // A tag that can't be read fails the test. It must not crash: macOS shows a crash of the test app to the user.
    private func v(_ s: String, file: StaticString = #filePath, line: UInt = #line) -> AppVersion {
        if let version = AppVersion.parse(s) { return version }
        XCTFail("not a version: " + s, file: file, line: line)
        return AppVersion(core: [-1, 0, 0], pre: [])
    }

    func testOrdering() {
        XCTAssertTrue(v("1.0.0-rc1") < v("1.0.0-rc2"))
        XCTAssertTrue(v("1.0.0-rc2") < v("1.0.0"))
        XCTAssertTrue(v("1.0.0") < v("1.0.1"))
        XCTAssertTrue(v("1.0.0-rc.9") < v("1.0.0-rc.10"))
        XCTAssertTrue(v("1.0.0-alpha1") < v("1.0.0-beta1"))
        XCTAssertTrue(v("1.0.0-beta2") < v("1.0.0-rc1"))
        XCTAssertTrue(v("1.9.0") < v("1.10.0"))
        XCTAssertTrue(v("0.9.9") < v("1.0.0-rc1"))
    }

    func testTagFormatsAreEqual() {
        XCTAssertEqual(v("v1.0.0-rc1"), v("1.0.0-rc.1"))
        XCTAssertEqual(v("1.0.0-RC1"), v("1.0.0 RC1"))
        XCTAssertEqual(v("1.0.0rc1"), v("v1.0.0-rc1"))
        XCTAssertEqual(v("v1.0"), v("1.0.0"))
        XCTAssertEqual(v("V2"), v("2.0.0"))
        XCTAssertEqual(v("1.0.0+build7"), v("1.0.0"))
    }

    func testUnparsableTags() {
        XCTAssertNil(AppVersion.parse(""))
        XCTAssertNil(AppVersion.parse("latest"))
        XCTAssertNil(AppVersion.parse("nightly-2026"))
    }

    func testDisplayAndFlags() {
        XCTAssertEqual(v("v1.0.0-rc.1").display, "1.0.0 RC 1")
        for tag in ["1.1.0-beta1", "v1.1.0-beta.1", "1.1.0 Beta1"] {
            XCTAssertEqual(v(tag), v("1.1.0-beta1"))
            XCTAssertEqual(v(tag).display, "1.1.0 Beta 1")
            XCTAssertEqual(v(tag).number, "1.1.0")
            XCTAssertEqual(v(tag).preLabel, "Beta 1")
        }
        XCTAssertEqual(v("1.1.0-beta2").preLabel, "Beta 2")
        XCTAssertNil(v("1.1.0").preLabel)
        XCTAssertTrue(v("1.0.0") < v("1.1.0-beta1") && v("1.1.0-beta1") < v("1.1.0-beta2") && v("1.1.0-beta2") < v("1.1.0"))
        XCTAssertEqual(v("1.2.3").display, "1.2.3")
        XCTAssertTrue(v("1.0.0-rc1").isPrerelease)
        XCTAssertFalse(v("1.0.0").isPrerelease)
    }

    func testBetaPreferenceDefaultsFollowTheRunningBuild() {
        let d = UserDefaults(suiteName: "macPianoTests.beta")!
        d.removePersistentDomain(forName: "macPianoTests.beta")
        XCTAssertTrue(BetaPreference.isOn(defaults: d, runningIsPrerelease: true))    // RC build: on until the user decides
        XCTAssertFalse(BetaPreference.isOn(defaults: d, runningIsPrerelease: false))  // final build: off
        BetaPreference.set(false, defaults: d)                                        // the user's choice sticks
        XCTAssertFalse(BetaPreference.isOn(defaults: d, runningIsPrerelease: true))
        BetaPreference.set(true, defaults: d)
        XCTAssertTrue(BetaPreference.isOn(defaults: d, runningIsPrerelease: false))
        d.removePersistentDomain(forName: "macPianoTests.beta")
    }

    func testChannelsFollowTheBetaChoice() {
        XCTAssertEqual(UpdateRules.channels(includeBeta: true), ["beta"])
        XCTAssertEqual(UpdateRules.channels(includeBeta: false), [])     // final releases have no channel and are always offered
    }

    func testFeedVersionIsShownInWords() {
        XCTAssertEqual(UpdateRules.display("1.1.0-beta2"), "1.1.0 Beta 2")
        XCTAssertEqual(UpdateRules.display("1.1.0"), "1.1.0")
        XCTAssertEqual(UpdateRules.display("weekly"), "weekly")
    }

    func testErrors() {
        XCTAssertEqual(UpdateRules.failure(code: 1003, underlying: nil), .notInApplications)
        XCTAssertEqual(UpdateRules.failure(code: 1005, underlying: nil), .notInApplications)
        XCTAssertEqual(UpdateRules.failure(code: 3001, underlying: nil), .signature)
        XCTAssertEqual(UpdateRules.failure(code: 3002, underlying: nil), .signature)
        XCTAssertEqual(UpdateRules.failure(code: 1002, underlying: nil), .offline)
        XCTAssertEqual(UpdateRules.failure(code: 2001, underlying: NSURLErrorDomain), .offline)
        XCTAssertEqual(UpdateRules.failure(code: 2001, underlying: nil), .download)
        XCTAssertEqual(UpdateRules.failure(code: 4005, underlying: nil), .install)
        XCTAssertEqual(UpdateRules.failure(code: 1, underlying: nil), .other)
        func sparkle(_ code: Int, _ inner: NSError? = nil) -> NSError {
            NSError(domain: "SUSparkleErrorDomain", code: code, userInfo: inner.map { [NSUnderlyingErrorKey: $0] } ?? [:])
        }
        XCTAssertEqual(UpdateRules.failure(sparkle(4005, sparkle(4005, sparkle(3002)))), .signature)
        XCTAssertEqual(UpdateRules.failure(sparkle(4005, NSError(domain: NSCocoaErrorDomain, code: 3002))), .install)
        XCTAssertEqual(UpdateRules.failure(sparkle(2001, NSError(domain: NSURLErrorDomain, code: -1009))), .offline)
    }

    // Without this entitlement macOS refuses to load Sparkle in an app signed without a team, and macPiano crashes at launch.
    func testEntitlementForSparkle() throws {
        let task = try XCTUnwrap(SecTaskCreateFromSelf(nil))
        XCTAssertEqual(SecTaskCopyValueForEntitlement(task, "com.apple.security.cs.disable-library-validation" as CFString, nil) as? Bool, true)
    }

    func testUpdateFrequency() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "macPianoTests.updateFrequency"))
        defer { d.removePersistentDomain(forName: "macPianoTests.updateFrequency") }
        d.removePersistentDomain(forName: "macPianoTests.updateFrequency")
        XCTAssertEqual(UpdateFrequency.saved(defaults: d), .onOpen)
        for f in UpdateFrequency.allCases { f.save(defaults: d); XCTAssertEqual(UpdateFrequency.saved(defaults: d), f) }
        d.set(9, forKey: UpdateFrequency.key)
        XCTAssertEqual(UpdateFrequency.saved(defaults: d), .onOpen)

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func due(_ f: UpdateFrequency, hoursAgo: Double?, atLaunch: Bool) -> Bool {
            f.isDue(last: hoursAgo.map { now.addingTimeInterval(-$0 * 3600) }, now: now, atLaunch: atLaunch)
        }
        XCTAssertTrue(due(.onOpen, hoursAgo: 0, atLaunch: true))
        XCTAssertFalse(due(.onOpen, hoursAgo: 1000, atLaunch: false))
        for launch in [true, false] {
            XCTAssertFalse(due(.never, hoursAgo: nil, atLaunch: launch))
            XCTAssertTrue(due(.daily, hoursAgo: nil, atLaunch: launch))
            XCTAssertFalse(due(.daily, hoursAgo: 23, atLaunch: launch))
            XCTAssertTrue(due(.daily, hoursAgo: 24, atLaunch: launch))
            XCTAssertFalse(due(.weekly, hoursAgo: 167, atLaunch: launch))
            XCTAssertTrue(due(.weekly, hoursAgo: 168, atLaunch: launch))
            XCTAssertTrue(due(.weekly, hoursAgo: -5, atLaunch: launch))
        }
    }

    // A check without internet isn't saved, so the next one stays due.
    func testOnlyAWorkingCheckIsSaved() throws {
        let name = "macPiano.tests.lastcheck"
        let d = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { d.removePersistentDomain(forName: name) }
        d.removePersistentDomain(forName: name)
        d.set(Date(), forKey: "SULastCheckTime")                 // what Sparkle saves, also when it fails
        XCTAssertNil(UpdateFrequency.lastCheck(defaults: d))
        XCTAssertTrue(UpdateFrequency.daily.isDue(last: UpdateFrequency.lastCheck(defaults: d), atLaunch: false))
        UpdateFrequency.checked(defaults: d)
        XCTAssertFalse(UpdateFrequency.daily.isDue(last: UpdateFrequency.lastCheck(defaults: d), atLaunch: false))
    }

    @MainActor func testUpdaterAnswersSparklesListWasRead() {
        XCTAssertTrue(UpdateChecker.shared.responds(to: NSSelectorFromString("updater:didFinishLoadingAppcast:")))
    }
}
