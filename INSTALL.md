# Installing

## On the Apple Watch (recommended)

1. Pair the watch with an iPhone and enable **Developer Mode** if your watchOS version asks
   for it (Settings → Privacy & Security → Developer Mode on watchOS 9+; on watchOS 8 it is
   controlled by the iPhone's developer settings).
2. Open `AidokuWatch.xcodeproj` in Xcode on a Mac.
3. Pick the **AidokuWatch** scheme and your paired watch as the destination.
4. Sign with your team (a free Apple ID works, but the app expires after 7 days).
5. Press **Run**. Xcode installs the watch-only app directly on the watch.

The app does not need an iPhone companion to launch. On first launch it creates its database
and asks for notification permission.

## On the Apple Watch simulator

1. Add an Apple Watch simulator in Xcode (Window → Devices and Simulators).
2. Select the simulator as the run destination and press Run.

## Getting manga onto the watch

The watch has no Files app, so content arrives in one of these ways:

| Method | What it does |
|---|---|
| **In-app URL import** (Browse → Import Files, or Settings → Storage / Sync) | Downloads a `.cbz`, `.epub`, `.aib` or `.json` over HTTP(S) and imports it. |
| **Komga / Kavita / Suwayomi** source | Streams and downloads from your server directly over Wi-Fi. |
| **WatchConnectivity** | A companion iPhone app implementing `docs/SYNC_PROTOCOL.md` can send files and metadata. |
| **Xcode device container** | Window → Devices and Simulators → select the watch → Installed Apps → Aidoku → Download Container. Place files in `AppData/Library/Application Support/LocalLibrary` (CBZ/EPUB) or the `Incoming` folder, then upload the container back. |

Aidoku `.aib` backups from the iPhone app restore library metadata, chapters, categories,
history, progress and tracker links - not page images. Re-download or transfer pages separately.
Downloaded chapters on the watch are kept in the app container and can be read offline.

## Storage expectations

- Series 3 has 8 GB (some models 16 GB) of shared storage; reserve at least 200 MB free.
  The app refuses to start a download when storage is low and says so.
- A 200-page chapter with watch-optimized images is typically a few MB; originals can be
  much larger. Use Settings → Downloads → Quality = Watch Optimized on Series 3.
- Settings → Storage shows the database, page cache, covers and downloads, and can clear them.

## Removing the app

Long-press the app icon on the watch and delete it. Its database and downloads are removed with
it. Back up first (Settings → Sync & Backup → Export Backup Now) if you want to keep your library.
