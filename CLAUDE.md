# CLAUDE.md — foqos-ipad (personal fork of awaseem/foqos)

Read `AGENTS.md` (upstream coding guidelines) and `docs/ipad-sync/HANDOFF.md` (current task) before any change.

## Current task
Add an iPad "receiver mode": iPhone NFC tap starts/stops a session; iPad applies/lifts a ManagedSettings
shield for the same profile via iCloud sync. Work on branch `feat/ipad-sync`. Follow HANDOFF milestones in order.

## Invariants
1. Do not change existing iPhone-only or Mac-sync behavior. Sync record changes must be additive/back-compatible.
2. The iPad never publishes session state and never ends a session.
3. Never sync FamilyActivitySelection / app tokens between devices — sync profileId + state only.
4. Spikes (milestones 1–2) come before production code; record findings in `docs/ipad-sync/SPIKE.md`.
5. Test-first for pure logic (record codec, state→action mapping). Don't weaken tests to pass.
6. Run `make lint` before committing. 2-space indent, per AGENTS.md.
