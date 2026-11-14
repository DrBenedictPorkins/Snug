# Snug — prototype spec

An iPhone app that captures a real object, or the spot a new part must fit,
as a metric 3D mesh. The mesh is then used in FreeCAD to design a part that fits.
This prototype answers one question: **is the phone's scale accurate enough for fit work?**

## Target

- Device: iPhone with LiDAR (tested on iPhone 15 Pro Max).
- iOS 18+ (ObjectCaptureSession; exact mesh raycast needs ShapeResource.generateStaticMesh). iPhone only: `TARGETED_DEVICE_FAMILY = 1`.
- SwiftUI, RealityKit. No third-party dependencies.
- Project setup: About screen, DEV/PROD badge, dual bundle IDs.

## Scope

### 1. Capture

- Use Apple's `ObjectCaptureSession` + `ObjectCaptureView` (guided capture UI).
- Two modes, chosen on the start screen:
  - **Object:** the normal flow (`startDetecting` → bounding box → `startCapturing`).
  - **Area:** skip `startDetecting`, go straight to `startCapturing`.
    For walls, brackets in place, and things you cannot walk around.
- Each scan gets its own folder: `Documents/Scans/<yyyy-MM-dd_HHmmss>_<mode>/`
  containing `Images/` and `Checkpoint/`.

### 2. Reconstruct on device

- `PhotogrammetrySession` with `.modelFile(url:, detail: .reduced)`.
  The other detail levels are unavailable on iOS.
- Show progress. Write `model.usdz` into the scan folder.

### 3. Export

- Export the mesh as **STL in millimetres**, plus the original USDZ.
  - Load with `MDLAsset`, scale ×1000 (USDZ is metres), export.
  - Check `MDLAsset.canExportFileExtension("stl")` at runtime. If false, export OBJ and say so in the UI.
- Export the `Images/` folder as a zip. These images are reconstructed on the Mac at `.full`/`.raw` detail for comparison.
- Share through the system share sheet (AirDrop to the Mac, or Files).

### 4. Measure

- A viewer for the reconstructed model (RealityKit `RealityView` or `ARView` non-AR mode), with orbit and zoom.
- **Two-point distance:** tap two points on the mesh surface (raycast against the model entity).
  Show the distance in mm, to 0.1 mm. Show the two points as small spheres and a line.
- Keep a list of measurements per scan, saved as `measurements.json` in the scan folder.
  Fields: label, point A, point B, and distance in mm.

### 5. Scan list

- A home screen lists past scans: date, mode, and whether a model exists.
- Each row offers: view/measure, export, delete (with confirmation).

## Out of scope for the prototype

- Turning the mesh into holes, faces, and threads (done on the Mac in Python for now).
- Cloud anything, accounts, sync.
- Texture quality work.
- iPad.

## Accuracy test (the point of the prototype)

A calibration block with known dimensions is printed on an FDM printer and measured with calipers.

1. Scan the block in Object mode. Reconstruct on the phone.
2. In the app, measure each reference dimension. Record app vs caliper values.
3. AirDrop the images to the Mac. Reconstruct at `.full`. Measure the same dimensions there.
4. Repeat in Area mode with the block placed against a wall.

Report the error per dimension and per mode in a table. No accuracy target is assumed. The numbers decide whether the idea is viable.

## Deliverable

- An Xcode project that builds and runs on the iPhone 15 Pro Max.
- A README with run steps.
- Manual test notes for each section above.
