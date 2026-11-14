# Snug

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

Snug is an iOS app that captures a real object, or the spot where a part must fit, as a metric 3D mesh using an iPhone with LiDAR. The mesh can be measured in the app and exported as STL in millimetres for use in CAD. It is a prototype built to test whether the scale of phone-captured meshes is accurate enough for fit work.

## Status

Prototype. Accuracy has not been measured yet. The procedure for measuring it is in [TESTING.md](TESTING.md); no results are published and no accuracy target is assumed.

## Features

- Capture in two modes using Apple's `ObjectCaptureSession`: Object (detect and bound the object, then capture) and Area (capture directly, for surfaces and things that cannot be walked around).
- On-device reconstruction with `PhotogrammetrySession` at `.reduced` detail, the level available on iOS.
- Two-point measurement on the reconstructed mesh, shown in millimetres to 0.1 mm and saved per scan.
- Export as STL (millimetres), USDZ, and a zip of the captured images. If STL export is unavailable at runtime, OBJ is exported instead and the UI says so.
- A Mac command-line tool (`MacTool/`) that reconstructs the exported images at `.full` or `.raw` detail.

## Requirements

- iPhone with a LiDAR scanner, iOS 18 or later. iPhone only.
- Xcode 16 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen).
- macOS 15 or later, to build the Mac tool.
- No third-party dependencies.

## Build and run

```bash
brew install xcodegen
xcodegen generate
open Snug.xcodeproj
```

`Snug.xcodeproj` is generated from `project.yml` and is not committed.

`project.yml` sets `DEVELOPMENT_TEAM` to the author's team. Replace it with your own team ID, or change the signing team in Xcode after generating. Capture requires a physical device with LiDAR; the simulator cannot capture.

The Debug configuration installs as "Snug Dev" with bundle ID `com.byteclub.snug.app.dev` and shows a DEV badge. Release uses `com.byteclub.snug.app` with manual signing against a provisioning profile named "Snug AppStore"; change both if you build Release.

## Usage

1. **Scan.** Tap New Scan and choose Object or Area. In Object mode, frame the object, confirm the bounding box, and start capture. In Area mode, capture starts immediately. Follow the guided capture UI.
2. **Reconstruct.** After capture, reconstruction starts on the device and writes `model.usdz` into the scan folder. A scan that has images but no model can be reconstructed later from its detail screen.
3. **Measure.** Open a scan that has a model. Orbit and zoom, then tap two points on the surface. The distance appears in millimetres and the measurement is saved to `measurements.json`.
4. **Export.** Open the Export screen and share STL, USDZ, or the images zip through the system share sheet (for example AirDrop to a Mac).

## Mac tool

`MacTool/` is a Swift package containing `snug-recon`, which reconstructs a scan's images at higher detail than the phone allows and writes USDZ and STL (millimetres). Build and options are in [MacTool/README.md](MacTool/README.md).

```bash
cd MacTool
swift build -c release
.build/release/snug-recon block_Images.zip --detail full --out ./out
```

## Data layout

Scans are stored in the app's Documents folder, which is visible in the Files app under On My iPhone > Snug.

```
Documents/Scans/<yyyy-MM-dd_HHmmss>_<object|area>/
  Images/            captured photos
  Checkpoint/        ObjectCaptureSession checkpoint
  model.usdz         reconstructed model
  measurements.json  saved two-point measurements
  Export/            exported STL/OBJ, USDZ, and images zip
```

## Units

USDZ files are in metres. RealityKit applies the file's `metersPerUnit` when loading, so measurements in the viewer are taken in metres and reported in millimetres. The exported STL is scaled by 1000 and is in millimetres.

## Project structure

- `Snug/App/`: app entry point and build info.
- `Snug/Home/`: scan list, scan detail, About screen.
- `Snug/Capture/`: capture flow and on-device reconstruction.
- `Snug/Measure/`: model viewer and two-point measurement.
- `Snug/Export/`: STL/OBJ export and images zip.
- `Snug/Model/`: scan storage and measurement types.
- `SnugTests/`: unit tests.
- `MacTool/`: `snug-recon` command-line tool and `SnugMesh` library.
- `scripts/`: release script.
- `project.yml`: XcodeGen project spec.

## Testing

Unit tests:

```bash
xcodebuild -scheme Snug -destination 'platform=iOS Simulator,name=<simulator>' test
```

Mac tool tests: `cd MacTool && swift test`.

[TESTING.md](TESTING.md) holds the manual test notes for each feature and the accuracy test procedure.

## Release

`scripts/release.sh` reads the version from `project.yml`, updates `CHANGELOG.md` if present, commits, tags `vX.Y.Z`, and bumps `project.yml` to the next version. Pushing a `v*` tag runs `.github/workflows/testflight.yml`, which stamps a datetime build number, archives, and uploads to TestFlight. The workflow also runs on a schedule and on manual dispatch.

Required GitHub secrets:

- `DIST_CERTIFICATE_BASE64`
- `DIST_CERTIFICATE_PASSWORD`
- `KEYCHAIN_PASSWORD`
- `PROVISIONING_PROFILE_BASE64`
- `ASC_API_KEY_ID`
- `ASC_API_ISSUER_ID`
- `ASC_API_KEY_CONTENT`

`ExportOptions.plist` contains the team ID and provisioning profile name; change them for your own account.

## License

MIT. See [LICENSE](LICENSE).
