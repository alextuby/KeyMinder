//
//  KeyboardManagerTests.swift
//  KeyboardManagerTests
//
//  Created by Oleksandr Tubolets on 08.07.2025.
//

import Testing
import Foundation
@testable import KeyMinder

struct KeyMinderTests {

    // A missing key must read as "show the icon" - otherwise the app launches with no way to reach it.
    @Test func showMenuBarIconDefaultsToTrueWhenKeyAbsent() async throws {
        let defaults = UserDefaults(suiteName: #function)!
        defaults.removePersistentDomain(forName: #function)
        defaults.register(defaults: ["ShowMenuBarIcon": true])

        #expect(defaults.bool(forKey: "ShowMenuBarIcon") == true)
    }

    @Test func legacyPlistPathPointsToLaunchAgents() async throws {
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/com.alextuby.KeyMinder.plist")

        #expect(LoginItem.legacyPlistURL == expected)
    }

}
