# SnugRecon (snug-recon)

macOS command-line tool. Reconstructs a Snug scan's `Images/` folder with
PhotogrammetrySession at a chosen detail level and writes the model as USDZ
(metres) and STL (millimetres).

Requires macOS 15+, Apple Silicon or a Mac with a supported GPU, Swift 6. No third-party dependencies.

## Build

```
swift build -c release
```

Binary: `.build/release/snug-recon`.

## Usage

```
snug-recon <images-folder-or-zip> [--detail full|raw|medium|reduced|preview]
           [--out <dir>] [--ordering unordered|sequential]
           (--keep-surroundings | --no-background)
           [--sensitivity normal|high]
```

Defaults: `--detail full`, `--out ./snug-recon-out`, `--ordering unordered`, `--sensitivity high`.
Background has no default: pass `--keep-surroundings` (area scans) or `--no-background` (object scans).

A `.zip` input (the app's `<scan>_Images.zip`) is extracted with `ditto -x -k` into a
temporary directory. The first folder containing images is used. The directory is removed on exit.

```
snug-recon ~/Downloads/block_Images.zip --no-background --out ~/scans/block
snug-recon ~/scans/block/Images --no-background --detail raw --sensitivity high --out ~/scans/block_raw
snug-recon block_Images.zip --no-background --detail reduced --out ./reduced
```

Use `--ordering sequential` only if the capture order is known to be continuous.

## Output

- `model_<detail>.usdz`: PhotogrammetrySession output, metres.
- `model_<detail>_mm.stl`: node transforms baked, vertices scaled x1000.
  If `MDLAsset.canExportFileExtension("stl")` is false, an OBJ is written instead and the tool says so.
- The bounding box (X x Y x Z, mm, 0.1 mm resolution) is printed to stdout.

Progress goes to stderr as a single updated line (percentage, ETA when the session reports one).
Exit status: 0 success, 1 runtime or reconstruction error, 2 argument error.

## Accuracy test

SPEC.md, "Accuracy test", step 3: the same images are reconstructed twice and compared.

1. Phone: on-device reconstruction (`.reduced`), measured in the app.
2. Mac: `snug-recon <scan>_Images.zip --no-background --detail full --out <dir>` (`--keep-surroundings` for an area scan), then measure the same
   reference dimensions on `model_full_mm.stl` in a mesh tool.
3. Optionally run `--detail reduced` on the Mac to separate a detail-level effect from a hardware effect.
4. Compare each against the caliper values, per dimension and per mode (Object, Area).

The STL is already in millimetres, so distances read directly.

## Tests

```
swift test
```

Covers the metres-to-millimetres export (0.01 m box exports as 10.0 mm), node transform baking, and argument parsing.
The end-to-end reconstruction path has not been exercised in tests; it needs real photographs.
