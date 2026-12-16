# ScanForge

iPhone captures with Object Capture; the Mac reconstructs with PhotogrammetrySession and exports STL/3MF. Shared code and the `scanforge` CLI live in `Packages/ScanForgeCore`. See README.md.

- Project files are generated: edit `project.yml`, then `xcodegen generate`. `ScanForge.xcodeproj` is not checked in.
- Photogrammetry code is macOS-only (`#if os(macOS)`); the iOS app only captures.
- Before a PR, run the `verify` skill (`.claude/skills/verify/SKILL.md`).
