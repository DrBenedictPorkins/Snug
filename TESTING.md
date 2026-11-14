# Snug manual test notes

Device: iPhone 15 Pro Max, Debug build ("Snug Dev"). Check each line and record the result.

## 1. Capture

- [ ] New Scan shows Object and Area, each with a one-line description. Expected: both listed.
- [ ] Object: bounding box appears after detection; Start Capture begins capture. Expected: guided UI shows progress.
- [ ] Area: capture starts without the detection step. Expected: no bounding box stage.
- [ ] After capture, Files app > On My iPhone > Snug > Scans shows `<date>_<mode>/Images` with images and `Checkpoint/`.
- [ ] Folder suffix matches the chosen mode (`_object` or `_area`).
- [ ] Cancel during capture. Expected: return to the scan list; no crash.

## 2. Reconstruct

- [ ] After capture, reconstruction starts and shows progress. Expected: progress value increases.
- [ ] On completion `model.usdz` exists in the scan folder.
- [ ] Row shows "Model" after returning to the list.
- [ ] Scan with images and no model: Reconstruct is offered in the detail screen and context menu.
- [ ] Scan with a model: Reconstruct is not offered.

## 3. Export

- [ ] Export screen offers STL (mm) and USDZ. If STL export is unsupported, OBJ is offered and the UI says so.
- [ ] Share sheet opens; AirDrop to the Mac completes.
- [ ] STL opened in FreeCAD: a 50 mm feature measures 50 mm (not 0.05 or 50000).
- [ ] Images zip exports and unzips to the original image count.

## 4. Measure

- [ ] Viewer opens a scan with a model; orbit and pinch zoom work.
- [ ] Tap two surface points. Expected: two spheres, a line, distance in mm to 0.1.
- [ ] Measurement appears in the list; `measurements.json` exists in the scan folder.
- [ ] Leave and reopen the viewer. Expected: measurements persist.
- [ ] Delete a measurement. Expected: removed from the list and from `measurements.json`.

## 5. Scan list

- [ ] Rows show date and time, mode, image count, and "Model" or "No model".
- [ ] List is ordered newest first.
- [ ] New Scan, complete a capture. Expected: list reloads and shows the new scan.
- [ ] Tap a row. Expected: detail with View / Measure (model only), Reconstruct (images, no model), Export, Delete.
- [ ] Swipe left on a row: Delete. Confirmation names the scan folder. Cancel keeps it; confirm removes it.
- [ ] Long-press a row: Details, Reconstruct (conditional), Delete.
- [ ] Delete from the detail screen returns to the list without the scan.
- [ ] About (info button): version, build, build date, installed date, environment. Debug shows DEV.
- [ ] DEV badge is visible in the home nav bar.
- [ ] No scans: empty state is shown.

## Accuracy test

Reference: calibration block printed on an FDM printer, dimensions measured with calipers.

1. Scan the block in Object mode. Reconstruct on the phone.
2. In the app, measure each reference dimension. Record app and caliper values.
3. AirDrop the images to the Mac. Reconstruct at `.full` (see `MacTool/README.md`). Measure the same dimensions.
4. Repeat in Area mode with the block placed against a wall.
5. Report error (value minus caliper) per dimension and per mode.

No accuracy target is assumed.

| Dimension | Caliper (mm) | App Object (mm) | Mac .full Object (mm) | App Area (mm) | Mac .full Area (mm) | Errors |
|---|---|---|---|---|---|---|
| | | | | | | |
