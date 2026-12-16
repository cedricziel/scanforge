# ScanForge

Scan an object with an iPhone, get an STL or 3MF you can slice and print.

Early MVP. It works end to end on the author's hardware, and the rough edges are listed under [Known limits](#known-limits).

ScanForge has three parts:

- An iPhone/iPad app. It guides the capture with Apple Object Capture (`ObjectCaptureSession`), which needs a device with LiDAR.
- A Mac app. It reconstructs the model with `PhotogrammetrySession`, previews it, and exports STL or 3MF.
- A `scanforge` command-line tool in the Swift package. It does the reconstruction and export without the UI.

Exports are in millimetres, Z up, centred on the origin with the lowest point on z = 0. Bambu Studio and other slicers can load them as they are.

## Why the work is split

The first attempt reconstructed on the phone, and the results were poor. Object Capture on iPhone caps reconstruction at a low detail level. The Mac runs the same photos at much higher detail (`full`, `raw`, or a custom polygon budget).

The phone still matters. LiDAR captures carry depth and gravity with each photo. That gives the Mac real-world scale, the up direction, and cleaner background removal.

## How a scan moves

1. Capture on the iPhone. When you finish, the scan folder moves to iCloud Drive › ScanForge › Scans. If iCloud is off, it stays in Files › On My iPhone › ScanForge.
2. In the Mac app, pick the scan from the iCloud list, or use Open Folder for any folder of photos.
3. Pick a preset and press Reconstruct.
4. Preview the model.
5. Press Export STL or Export 3MF. The file lands next to the `.usdz`.

Start with Preview to check that the photos align. Then run Print.

### Scan folder layout

```
<name>/Images/      photos with depth and gravity, written by ObjectCaptureSession
<name>/Checkpoint/  the iPhone's alignment checkpoint, reused by the Mac
<name>/Models/      reconstructions, named <name>-<preset>.usdz
```

A plain folder of photos also works. Its images are the input, and models go into `Models/` inside it.

## Presets

| Preset    | What it does                                                                       |
| --------- | ---------------------------------------------------------------------------------- |
| Preview   | Fast. Use it to check that the capture aligns.                                     |
| Print     | Custom detail: up to 1M polygons, 2K diffuse texture only. What a slicer needs.    |
| Print max | Raw, unsimplified mesh. Slow and very large. For small or highly detailed objects. |
| Visual    | Full detail with full PBR textures. For looking at, not printing.                  |

## Options

| Option (Mac app)         | CLI flag                    | Default | Change it when                                                                         |
| ------------------------ | --------------------------- | ------- | -------------------------------------------------------------------------------------- |
| Images taken in order    | `--unordered` turns it off  | on      | The photos are a loose set, not a walk around the object. Ordered input aligns faster. |
| High feature sensitivity | `--high-sensitivity`        | off     | The result is lumpy, or reconstruction fails on a plain object. It costs time.         |
| Remove background        | `--no-masking` turns it off | on      | Parts of the object are missing. Common with photo sets that have no depth data.       |

In the Mac app, "Images taken in order" starts on only for scans that have a `Checkpoint/` folder or an `Images/` folder.

## Scale

LiDAR captures have real size, so exports come out at the true dimensions.

Photo-only sets have arbitrary scale and orientation. Measure the object and set its longest side in millimetres, in the Mac app's "Longest side (mm)" field or with `--longest` on the CLI.

## Getting good results

- Choose a matte, textured, opaque object. Shiny, transparent and very thin objects do not reconstruct well.
- Use even, diffuse light with no hard shadows.
- Put the object on a plain, non-reflective surface with room to walk around it.
- Fit the capture box tightly around the object.
- Fill much of the frame with the object, and keep shots overlapping.
- Move slowly. The app tells you when you are too fast, too close, too far or in the dark.
- Do three passes at different heights.
- Flip the object and scan again to capture the underside. The app offers this after each pass.

## Requirements

- Capture: iPhone or iPad on iOS/iPadOS 27 with LiDAR.
- Reconstruction: a Mac on macOS 27 with Apple silicon.
- Xcode 27.
- [XcodeGen](https://github.com/yonaskolb/XcodeGen): `brew install xcodegen`.

Running on a device needs signing with an Apple team that owns the iCloud container `iCloud.com.cedricziel.scanforge`. To use your own team, change the bundle ID, the container identifier and `DEVELOPMENT_TEAM` in `project.yml`. Also change `containerIdentifier` in `Packages/ScanForgeCore/Sources/ScanForgeCore/ScanFolder.swift`. XcodeGen regenerates the entitlements and `Info.plist` files from `project.yml`.

## Build

```sh
xcodegen generate
open ScanForge.xcodeproj
```

Build the `ScanForgeiOS` scheme for the phone and `ScanForgeMac` for the Mac.

Run the package tests:

```sh
cd Packages/ScanForgeCore && swift test
```

## Command line

Run from `Packages/ScanForgeCore`:

```
scanforge reconstruct <scan-or-photo-folder> [--preset preview|print|printMax|visual]
                      [--unordered] [--high-sensitivity] [--no-masking] [--out model.usdz]
scanforge export <model.usdz> [--format stl|3mf] [--scale 1.0 | --longest <mm>] [--out file]
scanforge info <model>
```

```sh
swift run -c release scanforge reconstruct ~/Scans/mug --preset print
swift run -c release scanforge export ~/Scans/mug/Models/mug-print.usdz --format 3mf --longest 80
swift run -c release scanforge info ~/Scans/mug/Models/mug-print.usdz
```

`reconstruct` defaults to `--preset print` and writes `<folder>/Models/<name>-<preset>.usdz`. `export` defaults to STL and writes next to the input. `info` prints the mesh size as stored and as it would print.

## Testing without an iPhone

`scripts/render-test-scan.swift` renders 60 synthetic views of a textured box and cylinder into a folder:

```sh
swiftc -O -o /tmp/render scripts/render-test-scan.swift && /tmp/render /tmp/test-scan
cd Packages/ScanForgeCore
swift run -c release scanforge reconstruct /tmp/test-scan --preset preview
```

Preview takes about 30 seconds on the author's Mac. The shapes need only a few thousand triangles, so this checks the pipeline, not detail.

## Releases

Merging the release-please PR tags a release and uploads both apps to TestFlight for internal testers (`.github/workflows/testflight.yml`, fastlane lanes `ios release` and `mac release`). Run the TestFlight workflow by hand to upload the current `main` without a release. Signing uses match; `scripts/fastlane-local.sh bootstrap_signing` creates the profiles once, and `scripts/setup-ci-secrets.sh` sets the CI secrets from 1Password.

## Known limits

- No on-device reconstruction.
- No hole filling or mesh repair. If you did not flip the object, the underside stays open.
- The apps have no tests. Only `ScanForgeCore` does.
