# Spud Imprint

Spud Imprint is a batch photo imprint and watermark tool.

[中文 README](README.md)

This repository is being modernized from an earlier Pillow script into a reusable Python package. The current priority is to stabilize the image processing core and CLI before building a modern cross-platform GUI on top of the same core.

## Current Status

- Python image processing core based on Pillow (frozen at tag `v0.1.0-python-prototype` as the reference baseline).
- Batch processing CLI as the first stable interface, with a Tauri 2 desktop prototype verified under `gui/`.
- Next-stage architecture planned as **Laxpud Colophon**: a unified pure-Rust core (library + native CLI) with a cross-platform Flutter UI. See [docs/tech/architecture.md](docs/tech/architecture.md).
- Phased roadmap: [docs/roadmap.md](docs/roadmap.md).

## Development Environment

`uv` is recommended for managing the Python virtual environment and dependencies:

```powershell
uv venv
uv pip install -e .
```

The standard `venv` workflow also works:

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -e .
```

## Run Batch Processing

```powershell
python -m spud_imprint batch `
  --input .\input `
  --output .\output `
  --config .\examples\config.example.toml
```

The command scans the input directory for common image formats, renders the configured imprint, and writes exported images into the output directory.

To validate a config file without processing images, run:

```powershell
python -m spud_imprint validate-config --config .\examples\config.example.toml
```

A valid config prints `Config OK`. Add `--dry-run` to `batch` to preview which images would be processed, and add `--verbose` when you need extra path details.

To render a single preview image, use `preview`:

```powershell
python -m spud_imprint preview `
  --input .\local\real-tests\input\P1074931.jpg `
  --output .\local\preview.jpeg `
  --config .\examples\config.example.toml
```

Reusable styles can be selected with `--template`, such as `classic`, `minimal`, or `poster-16x9`:

```powershell
python -m spud_imprint preview `
  --input .\local\real-tests\input\P1074931.jpg `
  --output .\local\preview.jpeg `
  --template minimal
```

To print the current version, use:

```powershell
python -m spud_imprint --version
```

Local source photos and generated outputs are intentionally ignored by Git. Put local real-photo test inputs here:

```text
local/real-tests/input/
```

Put corresponding outputs here:

```text
local/real-tests/output/
```

The `local/` directory is local-only and ignored by Git.

## Run Tests

```powershell
python -m unittest discover -s tests
```

The current tests use generated small images and temporary directories. Real photos are usually large and may contain private or copyrighted metadata, so they are not committed by default.

For local manual testing with real photos, run:

```powershell
python -m spud_imprint batch `
  --input .\local\real-tests\input `
  --output .\local\real-tests\output `
  --config .\examples\config.example.toml
```

## Packaging Check

The current Windows CLI portable package is validated with PyInstaller one-dir:

```powershell
.\scripts\build-windows.ps1
```

The script runs the default tests, builds `dist/spud-imprint-windows-x64/`, and runs a packaged CLI smoke test outside the source tree. See [docs/tech/packaging.md](docs/tech/packaging.md) for details.

## GUI Prototype

The desktop GUI prototype lives in `gui/` and uses Tauri 2 + React + TypeScript. The current prototype only selects an input directory, output directory, and config file, then calls the existing Python CLI and shows the processing log. The full interactive preview is planned for a later stage.

```powershell
cd gui
npm install
npm run tauri dev
```

See [docs/tech/gui-prototype.md](docs/tech/gui-prototype.md) for details.

## Development Rules

See [docs/tech/development.md](docs/tech/development.md) for repository conventions.

More documentation:

- [Project TODO](TODO.md)
- [Usage guide](docs/usage.md)
- [Configuration reference](docs/reference.md)
- [CLI packaging check](docs/tech/packaging.md)
- [GUI prototype](docs/tech/gui-prototype.md)
- [Beginner code walkthrough](docs/tech/code-walkthrough.md)
- [Architecture notes](docs/tech/architecture.md)

Key rules:

- The default README is Chinese, with `README.en.md` maintained alongside it.
- AI assistants should write new or edited Python comments and docstrings in Chinese; this is not a strict requirement for human contributors.
- Identifiers, CLI commands, logs, terminal output, and config keys remain English.
- Test assets should be small, sanitized, and reproducible fixtures; real working photos should not be committed directly.

## Roadmap

1. Preserve the original scripts under `legacy/`.
2. Stabilize the core modules under `src/spud_imprint`.
3. Improve the configuration-driven CLI.
4. Expand tests around metadata, layout, export, and end-to-end batch processing.
5. Validate CLI reuse through a lightweight desktop GUI prototype.
