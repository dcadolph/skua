import Foundation

// CloudSync mirrors the settings that should follow a person between their
// phone and Mac through iCloud key-value storage: places, plans, family,
// layouts, voice, units, and theme. Per-device state such as
// the last fix, stats, and notification bookkeeping stays local.
@MainActor
enum CloudSync {
    // didChange posts after settings arrive from another device, so stores
    // can re-read them.
    static let didChange = Notification.Name("SkuaCloudSyncDidChange")

    // standardKeys live in the app's own defaults.
    private static let standardKeys = [
        "skua.places", "skua.plans", "skua.layouts.v5", "skua.voice",
        "skua.imperial", "skua.smartstorm",
    ]

    // sharedKeys live in the App Group defaults the widgets also read.
    private static let sharedKeys = [Theme.themeKey]

    private static var started = false

    // start pulls what iCloud holds, pushes local settings iCloud lacks, then
    // keeps both sides in step. Calling it again does nothing.
    static func start() {
        guard !started else { return }
        started = true
        let cloud = NSUbiquitousKeyValueStore.default
        cloud.synchronize()
        for key in standardKeys + sharedKeys {
            if cloud.object(forKey: key) != nil {
                pull(key)
            } else {
                push(key)
            }
        }
        VoiceChoice.repair()
        NotificationCenter.default.addObserver(
            forName: NSUbiquitousKeyValueStore.didChangeExternallyNotification, object: cloud,
            queue: .main
        ) { note in
            let keys = note.userInfo?[NSUbiquitousKeyValueStoreChangedKeysKey] as? [String] ?? []
            MainActor.assumeIsolated { received(keys) }
        }
        NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { pushChanged() }
        }
    }

    // received copies keys another device changed into local defaults and
    // tells the stores.
    private static func received(_ keys: [String]) {
        let ours = keys.filter { standardKeys.contains($0) || sharedKeys.contains($0) }
        guard !ours.isEmpty else { return }
        ours.forEach(pull)
        VoiceChoice.repair()
        Theme.reload()
        NotificationCenter.default.post(name: didChange, object: nil)
    }

    // pushChanged sends every synced key whose local value differs from iCloud.
    private static func pushChanged() {
        let cloud = NSUbiquitousKeyValueStore.default
        for key in standardKeys + sharedKeys {
            let local = defaults(for: key).object(forKey: key) as? NSObject
            let remote = cloud.object(forKey: key) as? NSObject
            if local != remote {
                push(key)
            }
        }
    }

    // pull copies one key from iCloud into local defaults.
    private static func pull(_ key: String) {
        let value = NSUbiquitousKeyValueStore.default.object(forKey: key)
        let d = defaults(for: key)
        if (d.object(forKey: key) as? NSObject) != (value as? NSObject) {
            d.set(value, forKey: key)
        }
    }

    // push copies one key from local defaults to iCloud, clearing it there
    // when it is gone locally.
    private static func push(_ key: String) {
        let cloud = NSUbiquitousKeyValueStore.default
        if let value = defaults(for: key).object(forKey: key) {
            cloud.set(value, forKey: key)
        } else {
            cloud.removeObject(forKey: key)
        }
    }

    // defaults is the suite a key lives in.
    private static func defaults(for key: String) -> UserDefaults {
        sharedKeys.contains(key) ? SharedStore.defaults : .standard
    }
}
