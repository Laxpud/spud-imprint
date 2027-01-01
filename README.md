[简体中文](README.zh-CN.md)

# Spud Imprint (evolving to Laxpud Colophon)

A batch photo framing, imprint, and watermark tool for print, social sharing, and video outputs.

## Current Status

- The working code currently in this repository is the Python + Pillow CLI (`v0.1.0-python-prototype`), accompanied by a minimal Tauri 2 desktop prototype under `gui/`. Both are frozen as the reference baseline.
- **Laxpud Colophon** Phase 1 (Rust `crates/colophon-core` and native `colophon-cli`) and Phase 2 (Windows Flutter desktop workbench under `app/` wired via `crates/colophon-ffi` and `flutter_rust_bridge`) are complete, supporting v2 TOML/JSON schemas, print/social/video/original profiles, ICC transforms, EXIF policies, `cosmic-text` typography, `resvg` SVG logos, same-kernel preview rendering, drag micro-adjustment, and cancellable batch export. Phase 3 (multi-platform desktop/mobile-ready expansion, CI, and release packaging) is now in progress. See [Architecture](docs/tech/architecture.md), [v2 Schema Spec](docs/specs/spec-2026-12-27-config-schema.md), and [Roadmap](docs/roadmap.md).

## Environment Setup

Python CLI (`v0.1.0-python-prototype`) uses `uv` (or standard `venv`):

```powershell
uv venv
uv pip install -e .
```

## Quick Start

Batch process a directory with the example config:

```powershell
python -m spud_imprint batch `
  --input .\input `
  --output .\output `
  --config .\examples\config.example.toml
```

Single-image preview, config validation, and built-in templates (`classic`, `minimal`, `poster-16x9`):

```powershell
python -m spud_imprint validate-config --config .\examples\config.example.toml
python -m spud_imprint preview --input .\photo.jpg --output .\preview.jpeg --template minimal
```

Keep personal configs and real photos inside `local/` (git-ignored). See the [Usage Guide](docs/usage.md) and [v1 CLI & Config Reference](docs/reference.md) for daily workflows and full options.

With the native Rust CLI (`colophon-cli`), render print, social, and video outputs in one command:

```powershell
cargo run --release -p colophon-cli -- run `
  --input .\local\real-tests\input `
  --output .\local\real-tests\output `
  --style gallery-bottom-bar `
  --profile print-4x6-300dpi `
  --profile social-2048-srgb `
  --profile video-4k-16x9
```

## More Documentation

- [Current Tasks (TODO)](TODO.md)
- [Roadmap & Backlog](docs/roadmap.md)
- [Changelog](CHANGELOG.md)
- [Usage Guide](docs/usage.md)
- [v1 CLI & Config Reference](docs/reference.md)
- [v2 Config & Output Profile Spec](docs/specs/spec-2026-12-27-config-schema.md)
- [Technical Documentation](docs/tech/index.md) (architecture, development rules, code walkthrough, packaging, and Tauri prototype notes)
