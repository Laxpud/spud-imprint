[English](README.md)

# Spud Imprint（正在演进为 Laxpud Colophon）

一个面向打印、流媒体分享与视频输出的批量照片画框与水印工具。

## 当前状态

- 当前仓库内可直接运行的实现是 Python + Pillow CLI（`v0.1.0-python-prototype`），以及 `gui/` 下的 Tauri 2 最小桌面原型，均已打 tag 冻结作为参考基线。
- **Laxpud Colophon** 阶段 1（Rust 核心库 `crates/colophon-core` 与原生 `colophon-cli`）与阶段 2（通过 `crates/colophon-ffi` 与 `flutter_rust_bridge` 接入的 Windows 桌面 Flutter 工作台 `app/`）均已完成，支持 v2 TOML/JSON 配置、打印/流媒体/视频/原图规格、ICC 色彩转换、EXIF 策略、`cosmic-text` 排版、`resvg` SVG Logo、同内核实时缩略图预览、拖拽微调写回与可取消并发批量导出；当前正在推进阶段 3（多端桌面/移动就绪扩展与自动化发布流程）。详见[架构说明](docs/tech/architecture.md)、[v2 配置与输出规格契约](docs/specs/spec-2026-12-27-config-schema.md)与[路线图](docs/roadmap.md)。

## 环境准备

当前 Python CLI（`v0.1.0-python-prototype`）推荐使用 `uv`（也兼容标准库 `venv`）：

```powershell
uv venv
uv pip install -e .
```

## 快速开始

使用示例配置批量处理目录：

```powershell
python -m spud_imprint batch `
  --input .\input `
  --output .\output `
  --config .\examples\config.example.toml
```

单张预览、配置校验与内置模板（`classic`、`minimal`、`poster-16x9`）：

```powershell
python -m spud_imprint validate-config --config .\examples\config.example.toml
python -m spud_imprint preview --input .\photo.jpg --output .\preview.jpeg --template minimal
```

建议将个人配置与真实照片放在被 Git 忽略的 `local/` 目录。日常操作与完整选项见[使用说明](docs/usage.md)和[CLI 与配置参考（v1）](docs/reference.md)。

使用原生 Rust CLI（`colophon-cli`），一次命令同时导出打印、流媒体与视频三套成品：

```powershell
cargo run --release -p colophon-cli -- run `
  --input .\local\real-tests\input `
  --output .\local\real-tests\output `
  --style gallery-bottom-bar `
  --profile print-4x6-300dpi `
  --profile social-2048-srgb `
  --profile video-4k-16x9
```

## 更多文档

- [当前任务（TODO）](TODO.md)
- [路线图与 Backlog](docs/roadmap.md)
- [变更记录](CHANGELOG.zh-CN.md)
- [使用说明](docs/usage.md)
- [CLI 与配置参考（v1）](docs/reference.md)
- [v2 配置与输出规格契约](docs/specs/spec-2026-12-27-config-schema.md)
- [技术文档](docs/tech/index.md)（架构、开发与测试规范、代码导览、打包记录与 Tauri 原型说明）
