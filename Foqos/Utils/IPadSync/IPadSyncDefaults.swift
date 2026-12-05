import Foundation

/// App-group defaults shared by the app, the DeviceActivityMonitor extension and the iPad's
/// notification service extension.
enum IPadSyncDefaults {
  static let suiteName = "group.com.darebalogun.foqos"

  static var shared: UserDefaults? {
    UserDefaults(suiteName: suiteName)
  }
}
