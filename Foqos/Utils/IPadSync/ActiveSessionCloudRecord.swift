import CloudKit
import Foundation

/// The CloudKit private-database record the iPhone writes so a suspended iPad can be woken by a
/// `CKDatabaseSubscription` push. It carries identity, state, the profile's website rules as
/// plain domain strings, and the profile's app picks as opaque FamilyActivitySelection tokens (the
/// user's own devices only, through their private database). Profile names never leave the iPhone.
/// The web and app fields are optional, so records without them still decode.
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
    static let sequence = "sequence"
    static let domains = "domains"
    static let domainMode = "domainMode"
    static let appSelection = "appSelection"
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
  /// Nil on records written before the counter existed (spike builds).
  let sequence: Int64?
  let web: IPadWebRules
  let apps: IPadSyncedApps

  init(
    profileId: UUID?,
    state: ActiveProfileSyncRecord.State,
    sessionId: String?,
    updatedAt: Date,
    sequence: Int64? = nil,
    web: IPadWebRules = .none,
    apps: IPadSyncedApps = .none,
    schemaVersion: Int = ActiveSessionCloudRecord.currentSchemaVersion
  ) {
    self.profileId = profileId
    self.state = state
    self.sessionId = sessionId
    self.updatedAt = updatedAt
    self.schemaVersion = schemaVersion
    self.sequence = sequence
    self.web = web
    self.apps = apps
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
      sequence: (record[Field.sequence] as? NSNumber)?.int64Value,
      web: IPadWebRules(
        domains: record[Field.domains] as? [String] ?? [],
        // An unknown mode still blocks the listed domains.
        mode: (record[Field.domainMode] as? String).flatMap(IPadWebRules.Mode.init) ?? .block),
      apps: IPadSyncedApps(selectionData: record[Field.appSelection] as? Data),
      schemaVersion: record[Field.schemaVersion] as? Int ?? 1
    )
  }

  /// For the first save only. The record name is fixed, so a fresh `CKRecord` has no change tag and
  /// a later save of one fails with `serverRecordChanged`. After that, fetch the server record (or
  /// take it from the error) and use `applyIfNewer(to:)`.
  var marker: IPadSyncMarker { IPadSyncMarker(sequence: sequence, updatedAt: updatedAt) }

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
    record[Field.sequence] = sequence.map { NSNumber(value: $0) }
    record[Field.domains] = web.domains.isEmpty ? nil : web.domains
    record[Field.domainMode] = web.blocksAnything ? web.mode.rawValue : nil
    record[Field.appSelection] = apps.selectionData
  }

  /// Fetch-modify-save step. The app and the DeviceActivityMonitor extension both write this record,
  /// so a slower, older write must not roll the server back. Returns false when the server already
  /// holds a same-or-newer update and the save should be skipped. An undecodable server record is
  /// overwritten.
  @discardableResult
  func applyIfNewer(to record: CKRecord) -> Bool {
    if let server = try? Self(record: record),
      !IPadShieldPolicy.shouldApply(marker, after: server.marker, now: updatedAt)
    {
      return false
    }
    apply(to: record)
    return true
  }
}
