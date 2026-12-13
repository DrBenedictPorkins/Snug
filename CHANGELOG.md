# Changelog

## [Unreleased]

## [1.2.0] - 2026-12-12

- More room around the viewer tabs and below them.
- Notes tab in the scan viewer: notes typed or dictated, newest first, with edit and delete. Notes are saved in notes.json in the scan folder.
- Tap the model on the Notes tab to pin the next note to that point; selecting a pinned note highlights its pin.
- Dictation: hold the microphone button to dictate a note or a measurement label. Speech is turned into text on the iPhone; no audio is stored or sent.
- Measurement rename opens a sheet with the dictation button.
- Reconstructing a scan again removes note pins and keeps the note text.
- Measuring works only on the Measure tab (renamed from Measurements); other tabs show the model without measurement markers, and leaving the tab drops a half-made measurement.
- The back swipe is off in the scan viewer, so dragging the model no longer closes the screen; the Back button closes it.
- Measure tab: mode (with icons) and unit share one row; the unit is a compact menu.
- Fixed: deleting a measurement left part of its line and an end point drawn on the model.
- Privacy policy.

## [1.1.0] - 2026-12-03

- Themes: Workshop, Futuristic, Modern iOS and Clean & Slick, chosen from the gallery menu.
- Splash screen with version, build, build and install dates; reopened from the app icon in the gallery.
- Gallery header: inline "Projects" title (fixes the missing title on iOS 26) and a menu for Select, Theme and About.
- Exporting several scans asks first, showing the count and approximate size.
- Reconstruct on a Mac: next to every Reconstruct action; explains why, exports the photos and links to snug-recon on GitHub.
- Sample scan "Potted plant" in project "Sample", installed once.

## [1.0.0] - 2026-12-02

- Object and area capture with Object Capture (LiDAR devices).
- On-device reconstruction, with optional high sensitivity and photo-order settings.
- Reconstruct again, replacing the model and its measurements.
- Point-to-point and face-to-face measurement in millimetres, with magnifier.
- Export: STL (millimetres), USDZ, and a photos zip for Mac reconstruction.
- Projects gallery with tags and scan metadata.

[Unreleased]: https://github.com/DrBenedictPorkins/Snug/compare/v1.2.0...HEAD
[1.2.0]: https://github.com/DrBenedictPorkins/Snug/releases/tag/v1.2.0
[1.1.0]: https://github.com/DrBenedictPorkins/Snug/releases/tag/v1.1.0
[1.0.0]: https://github.com/DrBenedictPorkins/Snug/releases/tag/v1.0.0
