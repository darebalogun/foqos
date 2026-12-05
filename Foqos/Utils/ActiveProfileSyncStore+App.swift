extension ActiveProfileSyncStore {
  static func publish(session: BlockedProfileSession?) {
    let sessionSnapshot = session?.toSnapshot()
    let profileSnapshot = session.map { BlockedProfiles.getSnapshot(for: $0.blockedProfile) }
    publish(session: sessionSnapshot, profile: profileSnapshot)
    ActiveSessionCloudPublisher.publish(session: sessionSnapshot, profile: profileSnapshot)
  }
}
