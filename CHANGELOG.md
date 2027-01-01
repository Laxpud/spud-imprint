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
- **Windows desktop Flutter workbench (`app/` via `colophon-ffi`)**:
  - Same-kernel live thumbnail preview, configurable preview resolution, fullscreen preview viewer, output dimension / effective DPI / EXIF / warning status bar, and draggable element micro-adjustment across `frame` and `photo` zones.
  - Interactive style, element, and SVG logo editor with searchable system font picker, undo/redo, commented v2 TOML viewer, TOML/JSON config import/export, and cancellable streaming multi-profile batch export.
  - Watermark readability enhancements: per-character auto-contrast, feathered scrim backdrop, outline stroke, soft-shadow contour halo, and customizable EXIF date format placeholders.
- **Release & versioning discipline**:
  - Add `scripts/sync-version.py` (`--check`, `--tag`, `--print`, `--set`) treating `Cargo.toml` `[workspace.package].version` as the single version source synced to `app/pubspec.yaml`.
  - Establish bilingual root changelogs (`CHANGELOG.md` and `CHANGELOG.zh-CN.md`) and `main` + `dev` branch discipline.

### Changed

- Align active workspace development version to `0.2.0-dev` (`Cargo.toml`) and `0.2.0-dev+1` (`app/pubspec.yaml`), keeping `pyproject.toml` frozen at `0.1.0` for the legacy Python prototype.
- Reorganize repository documentation under `docs/` (`docs/tech/`, `docs/specs/`, `docs/discussions/`, `docs/archive/`) and maintain bilingual root `README.md` and `README.zh-CN.md`.

## [0.1.0-python-prototype] - 2026-06-08

Frozen reference baseline (`v0.1.0-python-prototype`, commit `e4fe2c7`).

### Added

- Python + Pillow batch framing and EXIF watermark CLI (`spud-imprint` / `python -m spud_imprint`) with `batch`, `preview`, and `validate-config` subcommands and `--dry-run` support.
- v1 TOML configuration model with built-in templates (`classic`, `minimal`, `poster-16x9`), blurred background, rounded corners, drop shadow, and JPEG DPI preservation.
- Windows x64 PyInstaller one-dir packaging script (`scripts/build-windows.ps1`) with automated smoke test.
- Minimal Tauri 2 + React desktop prototype (`gui/`) delegating batch execution to the Python CLI.

[zh]: CHANGELOG.zh-CN.md
