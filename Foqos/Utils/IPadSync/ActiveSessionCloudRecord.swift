import CloudKit
import Foundation

/// The CloudKit private-database record the iPhone writes so a suspended iPad can be woken by a
/// `CKDatabaseSubscription` push. It carries identity and state only: no profile names, domains or
/// app tokens ever leave the iPhone through this record.
struct ActiveSessionCloudRecord: Equatable {
  enum DecodingError: Error, Equatable {
    case wrongRecordType(String)
    case missingField(String)
    case unknownState(String)
    case malformedProfileId(String)
  }

  private enum Field {
    static let profileId = "profileId"
    static let state = "state"
    static let sessionId = "sessionId"
    static let updatedAt = "updatedAt"
    static let schemaVersion = "schemaVersion"
  }

  static let recordType = "ActiveSession"
  static let zoneID = CKRecordZone.ID(zoneName: "FoqosSync", ownerName: CKCurrentUserDefaultName)
  static let recordID = CKRecord.ID(recordName: "active", zoneID: zoneID)
  static let subscriptionID = "foqos-active-session"
  static let currentSchemaVersion = 1

  let profileId: UUID?
  let state: ActiveProfileSyncRecord.State
  let sessionId: String?
  let updatedAt: Date
  let schemaVersion: Int

  init(
    profileId: UUID?,
    state: ActiveProfileSyncRecord.State,
    sessionId: String?,
    updatedAt: Date,
    schemaVersion: Int = ActiveSessionCloudRecord.currentSchemaVersion
  ) {
    self.profileId = profileId
    self.state = state
    self.sessionId = sessionId
    self.updatedAt = updatedAt
    self.schemaVersion = schemaVersion
  }

  init(syncRecord: ActiveProfileSyncRecord) {
    self.init(
      profileId: syncRecord.profileId,
      state: syncRecord.state,
      sessionId: syncRecord.sessionId,
      updatedAt: syncRecord.updatedAt
    )
  }

  init(record: CKRecord) throws {
    guard record.recordType == Self.recordType else {
      throw DecodingError.wrongRecordType(record.recordType)
    }
    guard let rawState = record[Field.state] as? String else {
      throw DecodingError.missingField(Field.state)
    }
    guard let state = ActiveProfileSyncRecord.State(rawValue: rawState) else {
      throw DecodingError.unknownState(rawState)
    }
    guard let updatedAt = record[Field.updatedAt] as? Date else {
      throw DecodingError.missingField(Field.updatedAt)
    }

    var profileId: UUID?
    if let rawProfileId = record[Field.profileId] as? String {
      guard let parsed = UUID(uuidString: rawProfileId) else {
        throw DecodingError.malformedProfileId(rawProfileId)
      }
      profileId = parsed
    }

    self.init(
      profileId: profileId,
      state: state,
      sessionId: record[Field.sessionId] as? String,
      updatedAt: updatedAt,
      schemaVersion: record[Field.schemaVersion] as? Int ?? 1
    )
  }

  func makeRecord() -> CKRecord {
    let record = CKRecord(recordType: Self.recordType, recordID: Self.recordID)
    apply(to: record)
    return record
  }

  /// Writes every field onto `record`, clearing optional ones that are nil, so a fetched server
  /// record (with its change tag) can be updated in place without leaving stale values behind.
  func apply(to record: CKRecord) {
    record[Field.profileId] = profileId?.uuidString
    record[Field.state] = state.rawValue
    record[Field.sessionId] = sessionId
    record[Field.updatedAt] = updatedAt
    record[Field.schemaVersion] = schemaVersion
  }
}
