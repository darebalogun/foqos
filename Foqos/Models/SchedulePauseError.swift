import Foundation

enum SchedulePauseError: LocalizedError, Equatable {
  case sessionActive(profileName: String)

  var errorDescription: String? {
    switch self {
    case .sessionActive(let profileName):
      return "Stop \(profileName) before pausing its schedule."
    }
  }
}
