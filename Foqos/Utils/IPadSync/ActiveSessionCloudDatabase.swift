import CloudKit
import Foundation

/// The private-database operations the publisher needs, so the save logic can be tested without
/// CloudKit. Implementations throw `ActiveSessionCloudError` for the cases it handles.
protocol ActiveSessionCloudDatabase: Sendable {
  /// Returns nil when the record doesn't exist yet.
  func fetchActiveSession() async throws -> CKRecord?
  func save(_ record: CKRecord) async throws
  func createZone() async throws
}

/// CloudKit failures the iPad sync code reacts to. Kept apart from the publisher so the iPad's
/// notification extension can read the record without the publisher's dependencies.
enum ActiveSessionCloudError: Error, Equatable {
  case conflict(server: CKRecord)
  case zoneMissing
  case recordMissing
  case gaveUp

  static let containerIdentifier = "iCloud.com.darebalogun.foqos"

  static func classify(_ error: Error) -> ActiveSessionCloudError? {
    guard let error = error as? CKError else { return nil }
    switch error.code {
    case .serverRecordChanged:
      guard let server = error.serverRecord else { return nil }
      return .conflict(server: server)
    case .zoneNotFound, .userDeletedZone:
      return .zoneMissing
    case .unknownItem:
      return .recordMissing
    default:
      return nil
    }
  }
}

struct LiveActiveSessionCloudDatabase: ActiveSessionCloudDatabase {
  private var database: CKDatabase {
    CKContainer(identifier: ActiveSessionCloudError.containerIdentifier).privateCloudDatabase
  }

  func fetchActiveSession() async throws -> CKRecord? {
    do {
      return try await database.record(for: ActiveSessionCloudRecord.recordID)
    } catch {
      switch ActiveSessionCloudError.classify(error) {
      case .recordMissing: return nil
      case .some(let mapped): throw mapped
      case .none: throw error
      }
    }
  }

  func save(_ record: CKRecord) async throws {
    do {
      _ = try await database.save(record)
    } catch {
      throw ActiveSessionCloudError.classify(error) ?? error
    }
  }

  func createZone() async throws {
    _ = try await database.modifyRecordZones(
      saving: [CKRecordZone(zoneID: ActiveSessionCloudRecord.zoneID)], deleting: [])
  }
}
