<p align="center">
  <img src="Resources/Branding/logo.png" width="144" alt="iPhone Signal Finder logo">
</p>

# iPhone Signal Finder

A small native macOS hobby project inspired by a missing iPhone and a dead battery. Scan nearby Bluetooth advertisements, follow relative signal strength, and compare spots around the house.

**macOS 14+ · SwiftUI · CoreBluetooth · Swift Charts · MIT license**

This is an experimental signal explorer. A Find My candidate can be an iPhone, AirTag or another accessory; a match cannot identify your particular iPhone 16 or prove ownership.

## Build and run

Use Swift 6 / Xcode 16 or newer Command Line Tools on a Mac:

```sh
bash Scripts/test.sh
bash Scripts/build-app.sh
open "build/iPhone Signal Finder.app"
```

In VS Code, choose **Terminal → Run Task → Run iPhone Signal Finder**. The shared tasks also provide **Build iPhone Signal Finder** and **Test SignalCore**.

With full Xcode, open `iPhoneSignalFinder.xcodeproj`, select **iPhoneSignalFinder → My Mac**, and Run. The Swift package supports `swift test --disable-sandbox` when XCTest is available through full Xcode. The command-line test script runs the same focused checks without XCTest.

The app is locally ad hoc signed, with a stable bundle identifier (`com.local.iphonesignalfinder`), Bluetooth usage description and Bluetooth sandbox entitlement. It is not Developer ID signed or notarized. Generated apps and ZIPs stay in the ignored `build/` folder.

## Search

1. Click **Start Scan** and allow Bluetooth access. Scanning starts only when Bluetooth is on. For denied access, allow the app in **System Settings → Privacy & Security → Bluetooth**, then reopen it.
2. Choose a **Find My candidate**, or inspect **All Devices** for unnamed devices, nonconnectable advertisements and packets without manufacturer data.
3. Select and label an identifier. Follow the large rolling-median RSSI display and raw signal graph. **Less negative means stronger:** −50 dBm is stronger than −80 dBm.
4. Stay still and record a named room/spot, normally for 60 seconds. Compare completed recordings for the same identifier. Each saves its timestamps, sample count, median and variation (standard deviation in dB).
5. Use **Export** for observations or measurements as CSV. **Stop Scan** pauses reception; **Clear Results** clears the saved session.

The median window is configurable from 5–60 seconds. RSSI 127 is ignored. Readings older than 10 seconds are visibly stale, and trends require enough recent samples. Different peripheral identifiers remain separate; newly appearing candidates are highlighted for manual review when the selected one disappears.

## Finish and uninstall

Choose **Finish & Uninstall…** in the window footer or the **iPhone Signal Finder** app menu. Select this running copy of the `.app` when macOS asks for removal permission. The app stops scanning, moves itself to Trash and quits.

Saved observations and measurements are kept by default. Check **Also delete saved observations, labels and room measurements** to remove the local session as part of uninstalling. Exported CSV files are kept. Only the running app copy can be selected for removal; the source project and other copies are not removed. The app never uninstalls merely because you close its window.

## Limits and local data

Detection requires the phone to still broadcast and macOS to deliver the advertisement. **No results cannot establish absence or exhausted battery reserve.** Walls, objects and orientation affect reception. RSSI does not provide exact metres, compass direction, floor or GPS coordinates. The app cannot wake or ring a dead phone.

The standard matcher requires exactly **29 manufacturer-data bytes** beginning with **`4C 00 12 19`**. CoreBluetooth data does not include the outer `1E FF` advertising header. Other and malformed packets remain visible in All Devices. [Documented packet layout](https://github.com/koenvervloesem/openhaystack-zephyr/blob/main/modules/openhaystack/src/openhaystack.c).

No account, backend, telemetry or Bluetooth connections. Sessions are saved locally and restored paused. The graph cache keeps five minutes per identifier; the full observation log stops scanning at 250,000 callbacks so it can be exported and cleared. The sandboxed session normally lives at:

```text
~/Library/Containers/com.local.iphonesignalfinder/Data/Library/Application Support/com.local.iphonesignalfinder/session.json
```

## Testing and contributing

Focused checks cover packet parsing, RSSI analysis, measurements, CSV/JSON encoding and uninstall selection validation. Local compilation and signing have been checked. Interactive UI, the macOS Trash permission flow and real Bluetooth/reserve-power reception still need verification on a normal Mac session; sample-data checks do not establish hardware reception. GitHub CI builds the project without running Bluetooth scans.

For a labelled synthetic UI fixture that does not scan or write the saved session:

```sh
"build/iPhone Signal Finder.app/Contents/MacOS/iPhoneSignalFinder" --ui-fixture
```

Keep fixes small and describe what you actually tested. Do not commit personal captures, device identifiers, signing credentials or exports. The ignore rules cover local data, build files and editor state; synthetic CSV/ZIP fixtures are allowed under `Tests/**/Fixtures/` and `Tests/**/__fixtures__/`.

## License and artwork

[MIT](LICENSE). Independent hobby project, not affiliated with Apple. The original phone-and-radar logo was generated with OpenAI image generation. To regenerate the packaged icon from its source PNG, run `python3 Scripts/make-icon.py` before building.
