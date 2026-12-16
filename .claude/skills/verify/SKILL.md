---
name: verify
description: Check a ScanForge change end to end before a PR - core tests, both app builds, and a real reconstruction of a synthetic scan through the CLI. Use after changing anything under Packages/, App/ or project.yml.
---

# Verify ScanForge

Run from the repository root. Everything writes under a fresh temporary directory; nothing touches iCloud or the user's scans.

```bash
set -euo pipefail
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# 1. Core logic: mesh loading, print transform, STL/3MF writers, scan folders.
(cd Packages/ScanForgeCore && swift test)

# 2. Both apps compile. Signing is skipped; iCloud entitlements are not exercised.
xcodegen generate -q
for pair in "ScanForgeMac|platform=macOS" "ScanForgeiOS|generic/platform=iOS"; do
  xcodebuild -project ScanForge.xcodeproj -scheme "${pair%%|*}" -destination "${pair#*|}" \
    -derivedDataPath "$WORK/dd" CODE_SIGNING_ALLOWED=NO build -quiet
done

# 3. Real photogrammetry on 60 rendered views (about 30 s for Preview on Apple silicon).
swiftc -O -o "$WORK/render" scripts/render-test-scan.swift
"$WORK/render" "$WORK/scan/Images"
(cd Packages/ScanForgeCore && swift build -c release -q)
CLI="$(cd Packages/ScanForgeCore && swift build -c release --show-bin-path)/scanforge"
"$CLI" reconstruct "$WORK/scan" --preset preview
"$CLI" export "$WORK/scan/Models/scan-preview.usdz" --format 3mf --longest 80
unzip -t "$WORK/scan/Models/scan-preview.3mf"
```

Expected: all tests pass, both builds succeed, the reconstruction prints `done in …` with a few thousand triangles, and the 3MF reports `No errors` with the longest side at 80 mm.

## What this does not cover

- Capture on a device. `ObjectCaptureSession` needs a LiDAR iPhone or iPad; check capture changes on hardware.
- iCloud sync between iPhone and Mac. That needs signed builds with the `iCloud.com.cedricziel.scanforge` container.
- Detail. The synthetic object is flat-sided, so every preset yields a similar triangle count; compare presets on a real capture.
