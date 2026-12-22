# Sync protocol (WatchConnectivity)

This document defines the watch side of the sync protocol implemented by
`SyncManager` (`AidokuWatch/Sync/SyncManager.swift`). The original Aidoku iPhone app
does not include a watch companion, so live two-way sync requires a companion app (or a
future Aidoku release) that implements the phone side. Without one, the watch still supports:

- importing Aidoku `.aib` backups,
- exporting versioned JSON backups,
- receiving files over WatchConnectivity from any companion that sends them.

## Transports

| Data | API | Notes |
|---|---|---|
| Small progress batches | `updateApplicationContext` | Latest state wins; sent 5 s after the last page change and on backgrounding. |
| Full snapshots / queued messages | `transferUserInfo` | Queued and delivered even if the app is not reachable. |
| Backup and import files | `transferFile` | Received in `session(_:didReceive:)`, imported then deleted. |

All messages are dictionaries with one key:

```swift
"aidokuSyncPayload": Data  // JSON-encoded SyncEnvelope
```

## Envelope

```json
{
  "protocolVersion": 1,
  "sentAt": 779000000.0,
  "device": "Apple Watch",
  "message": null,
  "mangaProgress": [
    { "mangaID": "local|One Piece", "lastChapterID": "local|One Piece|ch-001", "lastPage": 12,
      "totalPages": 30, "updatedAt": 778999999.0 }
  ],
  "chapterProgress": [
    { "chapterID": "local|One Piece|ch-001", "mangaID": "local|One Piece", "page": 12,
      "totalPages": 30, "completed": false, "updatedAt": 778999999.0 }
  ],
  "library": [
    { "mangaID": "local|One Piece", "dateAdded": 778000000.0, "favorite": true,
      "categories": ["CATEGORY-UUID"] }
  ],
  "history": [
    { "mangaID": "local|One Piece", "chapterID": "local|One Piece|ch-001", "page": 12,
      "totalPages": 30, "date": 778999999.0 }
  ],
  "tracks": [
    { "mangaID": "local|One Piece", "trackerID": "aniList", "remoteID": "12345",
      "remoteTitle": "One Piece", "status": "reading", "lastChapterRead": 12.0,
      "score": null, "updatedAt": 778999999.0 }
  ],
  "settings": { "json": "{\"readerLayout\":\"paged\",...}", "updatedAt": 778999999.0 }
}
```

Every top-level field except `protocolVersion`, `sentAt` and `device` is optional: send only what
changed. Dates use the JSONEncoder default (seconds since 2001-01-01, matching `Date`'s
`timeIntervalSinceReferenceDate`) and are symmetric between both ends.

## Merge rules (never lose newer data)

1. `chapterProgress` / `mangaProgress` are applied only if the incoming `updatedAt` is strictly
   newer than the local `updated_at`.
2. `history` rows use an upsert guarded by `WHERE excluded.date > history.date`.
3. `library` additions are additive: manga are added, favorites are set, categories are only
   added (never removed by sync).
4. `tracks` are applied only if newer than the local record.
5. `settings` are applied only if `updatedAt` is newer than the local last change.
6. Unknown fields and unknown protocol versions are ignored, never fatal.

This means a stale snapshot from an old backup can never roll back your reading position.

## Companion app requirements (phone side)

To synchronize with the original Aidoku data on an iPhone, the phone app must:

1. Activate a `WCSession` with a delegate.
2. Read Aidoku's Core Data store (manga, chapters, library, history, tracks, categories) or ask
   Aidoku through an integration.
3. Send `SyncEnvelope` JSON under `aidokuSyncPayload` using the transports above.
4. Apply received envelopes with the same newest-wins rules.
5. Optionally transfer page files for downloads with `transferFile`.

Because the supplied Aidoku app is a compiled binary with no watch extension, adding this to it
requires recompiling Aidoku from its open-source project (GPL-3.0). That is outside this
repository and is explicitly listed as an iPhone-side requirement.

## Importing an Aidoku backup instead

Aidoku exports `.aib` backups on the iPhone. The watch importer (`AidokuBackup`) opens the ZIP,
finds the JSON payload, and maps the known Aidoku object names tolerantly:

- `manga`, `chapters`, `library`/`libraryEntries`, `categories`, `history`, `tracking`/`tracks`,
  `updates`, `readingSessions`
- Manga IDs like `source|key` are understood; other IDs are imported under an `imported` source.
- Dates may be Unix or 2001-reference timestamps; both are handled.

The exact `.aib` schema is not documented in the IPA, so unknown keys are ignored and the import
reports how many records it understood. Import never deletes existing manga or chapters.

## Security

- Tracker tokens and source passwords live in the Keychain and are not part of sync payloads.
- Only import backups from sources you trust: they can add library entries and overwrite progress
  with newer timestamps.
