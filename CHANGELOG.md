**English** | [简体中文][zh]

# Changelog

Public user-facing release notes in reverse chronological order.

## [Unreleased]

### Breaking Changes

- Introduce the **Laxpud Colophon** v2 configuration schema (`schema_version = 2`) split into `style`, `profile`, and `job` documents (TOML and JSON) with strict `deny_unknown_fields` validation and explicit unit objects (`ratio`, `px`, `mm`, `pt`). v2 is not backward-compatible with the frozen `v0.1.0-python-prototype` v1 fields (`layout_mode`, `frame_mode`, `*_mm` / `*_relative`); existing v1 users can continue running `python -m spud_imprint` unchanged or adopt the native `colophon` CLI with built-in v2 presets (`colophon presets`).

### Added

- **Pure-Rust core (`colophon-core`) and native CLI (`colophon`)**:
  - Three-layer orthogonal rendering pipeline (`input normalization` × `style` × `output profile`) supporting `print` (physical mm + DPI + effective DPI warnings), `social` (max long edge + sRGB + EXIF privacy stripping + JPEG size-cap binary search), `video` (exact pixel frame dimensions), and `original` profiles.
  - Pure-Rust imaging, color, and typography stack: EXIF auto-orientation, Lanczos3 resizing (`fast_image_resize`), ICC color management (`moxcms`), multi-weight typography (`cosmic-text`), SVG brand logo rendering (`resvg`), rounded corners and alpha drop shadows (`tiny-skia`), and parallel batch export (`rayon`).
  - Native `colophon` subcommands: `presets`, `validate`, `inspect-layout`, `render`, and `run` (supporting `--dry-run`, `--set KEY=VALUE`, `--logos-dir`, and multi-profile batch output).
  - Built-in v2 presets: 5 output profiles (`print-4x6-300dpi`, `print-canon-kp108in-300dpi`, `print-a4-300dpi`, `social-2048-srgb`, `video-4k-16x9`) and 4 visual styles (`gallery-bottom-bar`, `minimal-white`, `postcard-date-overlay`, `blurred-poster`).
- **Cross-platform Flutter workbench (`app/` via `colophon-ffi`)**:
  - Same-kernel live thumbnail preview, configurable preview resolution, fullscreen preview viewer, output dimension / effective DPI / EXIF / warning status bar, and draggable element micro-adjustment across `frame` and `photo` zones.
  - Interactive style, element, and SVG logo editor with searchable system font picker, undo/redo, commented v2 TOML viewer, TOML/JSON config import/export, and cancellable streaming multi-profile batch export.
  - Watermark readability enhancements: per-character auto-contrast, feathered scrim backdrop, outline stroke, soft-shadow contour halo, and customizable EXIF date format placeholders.
  - macOS (`app/macos/`) and Linux (`app/linux/`) desktop host configurations (`Laxpud Colophon` / `com.laxpud.colophon`, macOS 12.0 target with user-selected read-write entitlements, Cargokit integration) alongside polished Windows runner metadata.
  - Responsive compact/portrait layout below `960px` (photo queue Drawer, photo switcher bar, collapsible inspector, Material 3 bottom `NavigationBar`), platform-aware UI/monospace typography and undo/redo shortcuts/tooltips, and `MediaStorageService` / `StorageCapabilities` abstraction ready for mobile photo-gallery adapters.
- **CI, release automation, and versioning discipline**:
  - Upgrade `.github/workflows/ci.yml` to run single-source version checks, Python prototype tests, multi-OS (Windows/Linux/macOS) Rust workspace `test` + `clippy --all-targets -- -D warnings`, and Flutter `analyze` + live-FFI `test`.
  - Add `.github/workflows/release.yml` for tag-triggered and dry-run multi-OS CLI and desktop builds, `SHA256SUMS.txt` checksums, optional signing hooks, and draft GitHub Releases, plus PowerShell 5.1 local Windows packager `scripts/package-windows-release.ps1` with ZIP packaging, checksums, and extracted smoke tests.
  - Add `scripts/sync-version.py` (`--check`, `--tag`, `--print`, `--set`) treating `Cargo.toml` `[workspace.package].version` as the single version source synced to `app/pubspec.yaml`.
  - Establish bilingual root changelogs (`CHANGELOG.md` and `CHANGELOG.zh-CN.md`) and `main` + `dev` branch discipline.

### Changed

- Update the built-in and TOML defaults for `postcard-date-overlay` to gallery date format (`{date:%b %d, %Y}`), medium weight (`500`), `4.0%` font size, and `0.3%` letter spacing while preserving the bleed-compensated `6.5%` white border and soft-shadow readability protection.
- Enhance the Flutter workbench inspector controls: all parameter sliders adopt a Lightroom-style interaction model with clean border-highlighted click-to-activate mouse wheel fine-tuning (without scrolling the outer panel), double-click on the circular thumb to reset to defaults, fixed-geometry inline numeric editing, and compact `-`/`+` stepper buttons; unify the styling and `12px` typography of readability, auto-contrast, anchor-zone, alignment, and quick-position controls; soften input hint text contrast to distinguish placeholders from entered text.
- Upgrade the left photo queue sidebar to display memory-bounded (≤128 px) real photo thumbnails with smooth fade-in and graceful fallback on missing or unreadable files.
- Align active workspace development version to `0.2.0-dev` (`Cargo.toml`) and `0.2.0-dev+1` (`app/pubspec.yaml`), keeping `pyproject.toml` frozen at `0.1.0` for the legacy Python prototype.
- Reorganize repository documentation under `docs/` (`docs/tech/`, `docs/specs/`, `docs/discussions/`, `docs/archive/`) and maintain bilingual root `README.md` and `README.zh-CN.md`.

### Fixed

- Keep constant `FontWeight.w400` and consistent `Microsoft YaHei UI` typography across selected, active, and inline-editing states in inspector sliders, segmented/choice buttons, and the photo queue sidebar to prevent Windows DirectWrite font fallback and baseline shifts.
- Resolve all `cargo clippy --workspace --all-targets` warnings across `colophon-core` source and integration tests so multi-OS CI enforces `-D warnings` cleanly.

## [0.1.0-python-prototype] - 2026-06-08

Frozen reference baseline (`v0.1.0-python-prototype`, commit `e4fe2c7`).

### Added

- Python + Pillow batch framing and EXIF watermark CLI (`spud-imprint` / `python -m spud_imprint`) with `batch`, `preview`, and `validate-config` subcommands and `--dry-run` support.
- v1 TOML configuration model with built-in templates (`classic`, `minimal`, `poster-16x9`), blurred background, rounded corners, drop shadow, and JPEG DPI preservation.
- Windows x64 PyInstaller one-dir packaging script (`scripts/build-windows.ps1`) with automated smoke test.
- Minimal Tauri 2 + React desktop prototype (`gui/`) delegating batch execution to the Python CLI.

[zh]: CHANGELOG.zh-CN.md
