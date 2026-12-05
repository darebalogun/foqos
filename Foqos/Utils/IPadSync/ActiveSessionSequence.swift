import Foundation

/// Monotonic publish counter for the ActiveSession record, so the iPad can order updates without
/// trusting the iPhone's wall clock. It is time-seeded (milliseconds) so it keeps increasing after
/// a reinstall, and never goes backwards when the clock does. Stored in the app group so the app
/// and the DeviceActivityMonitor extension share it.
enum ActiveSessionSequence {
  static let storeKey = "ipadSync.activeSessionSequence"

  static var sharedDefaults: UserDefaults? {
    UserDefaults(suiteName: "group.com.darebalogun.foqos")
  }

  static func next(defaults: UserDefaults, now: Date = Date()) -> Int64 {
    let last = (defaults.object(forKey: storeKey) as? NSNumber)?.int64Value ?? 0
    let nowMilliseconds = Int64((now.timeIntervalSince1970 * 1000).rounded(.down))
    let next = max(last + 1, nowMilliseconds)
    defaults.set(NSNumber(value: next), forKey: storeKey)
    return next
  }
}
