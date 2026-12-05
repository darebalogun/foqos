import CoreServices
import Foundation

/// Decisions that keep Foqos running so app blocking can't be stopped by quitting it.
/// A launchd agent (Config/LaunchAgents) owns the long-running instance and relaunches it
/// after a crash or kill; copies opened by the user hand off to it.
enum KeepRunningPolicy {
  enum LaunchRole: Equatable {
    case run
    case handOffToAgent
  }

  static let agentLabel = "com.darebalogun.foqos.mac.agent"
  static let agentPlistName = "\(agentLabel).plist"
  static let agentEnvironmentKey = "FOQOS_LAUNCHED_BY_AGENT"

  static func isLaunchedByAgent(environment: [String: String]) -> Bool {
    environment[agentEnvironmentKey] == "1"
  }

  /// Only the agent-owned instance is relaunched by launchd, so a copy the user opens hands
  /// off to it whenever the agent is on.
  static func launchRole(launchedByAgent: Bool, agentEnabled: Bool) -> LaunchRole {
    launchedByAgent || !agentEnabled ? .run : .handOffToAgent
  }

  private static let systemQuitReasons: Set<OSType> = [
    OSType(kAELogOut), OSType(kAEReallyLogOut), OSType(kAEShowRestartDialog),
    OSType(kAERestart), OSType(kAEShowShutdownDialog), OSType(kAEShutDown),
  ]

  /// During an active session, a quit request from another app (for example Activity
  /// Monitor's Quit) is refused. Logout, restart and shutdown always proceed, and so does an
  /// in-process terminate that carries no Apple Event.
  static func allowsTermination(
    sessionActive: Bool, quitReason: OSType?, isAppleEvent: Bool = false
  ) -> Bool {
    guard sessionActive, isAppleEvent else {
      return true
    }
    guard let quitReason else {
      return false
    }
    return systemQuitReasons.contains(quitReason)
  }
}
