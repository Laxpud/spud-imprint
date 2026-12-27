# 架构说明

[返回技术入口][index]

- **核对基线**：`v0.1.0-python-prototype`（提交 `e4fe2c7`）
- **文档范围**：区分当前仓库内已冻结的 Python + Tauri 原型实现，以及 Laxpud Colophon 下一阶段的 Rust + Flutter 目标架构。

## 一、系统上下文（C4 L1）

无论是当前冻结的原型还是下一阶段目标架构，系统面向的核心使用场景一致：摄影师或用户传入已经后期好的照片及样式/规格配置，导出用于打印、流媒体分享或视频制作的成品图像。

```mermaid
flowchart LR
    user["摄影师 / 用户"] -->|"传入后期照片与配置"| system["Laxpud Colophon / Spud Imprint"]
    system -->|"导出成品与告警报告"| output["打印 / 流媒体 / 视频成品"]
```

## 二、当前已冻结实现（基线 `v0.1.0-python-prototype`，C4 L2/L3）

仓库当前代码仍是 Python + Pillow 核心、Python CLI、Windows PyInstaller 打包脚本，以及 `gui/` 下的 Tauri 2 + React/TS 最小批处理原型。该版本已打 Git tag `v0.1.0-python-prototype` 冻结作为参考基线，不再叠加复杂排版或旧版 Schema 兼容逻辑。

```mermaid
flowchart LR
    user["用户 / 桌面原型"] --> gui["gui/ (Tauri 2 + React)"]
    user --> cli["src/spud_imprint/cli.py"]
    gui -->|"调用子进程"| cli
    cli --> config["config.py + validation.py"]
    cli --> pipeline["pipeline.py"]
    pipeline --> canvas["canvas.py"]
    pipeline --> metadata["metadata.py"]
    pipeline --> text["text.py"]
    pipeline --> export["export.py"]
```

### 基线源码映射

| 模块或目录 | 职责 |
| --- | --- |
| [src/spud_imprint/cli.py](../../src/spud_imprint/cli.py) | `batch`、`preview`、`validate-config` 子命令、退出码与终端输出 |
| [config.py](../../src/spud_imprint/config.py)、[validation.py](../../src/spud_imprint/validation.py) | v1 TOML 加载、模板覆盖与字段校验 |
| [src/spud_imprint/pipeline.py](../../src/spud_imprint/pipeline.py) | 单图、预览与批处理流程编排 |
| [src/spud_imprint/canvas.py](../../src/spud_imprint/canvas.py) | 不缩放原图的虚拟画布、边距、圆角、阴影与模糊背景 |
| [metadata.py](../../src/spud_imprint/metadata.py)、[text.py](../../src/spud_imprint/text.py) | EXIF 分类读取、字段格式化与文字绘制 |
| [export.py](../../src/spud_imprint/export.py)、[resources.py](../../src/spud_imprint/resources.py) | 格式导出、DPI 写入与打包资源路径解析 |
| [spud-imprint.spec](../../packaging/windows/spud-imprint.spec)、[build-windows.ps1](../../scripts/build-windows.ps1) | Windows PyInstaller one-dir 构建与冒烟测试 |
| [gui/src/main.tsx](../../gui/src/main.tsx)、[gui/src-tauri/src/lib.rs](../../gui/src-tauri/src/lib.rs) | Tauri 2 + React/TS 最小桌面壳（仅选路径、调用 CLI 与展示日志） |
| [tests/](../../tests/) | 单元测试与合成 EXIF fixture（覆盖 CLI、配置、校验、画布、元数据、文字与导出） |

## 三、目标架构与阶段 1/2 已落地实现（Laxpud Colophon）

> **阶段 1 / 2 状态**：纯 Rust 核心库 `colophon-core`、原生 CLI `colophon-cli`、FFI 桥接层 `colophon-ffi` 与 Windows 桌面端 Flutter 工作台 `app/` 均已落地并通过自动化测试与构建验证；多端扩展与发布流程（阶段 3）仍处于规划中。配置契约见 [v2 Schema 规格][spec-v2]，分阶段推进计划见 [路线图][roadmap]。

### 1. Rust 工作区源码映射（已落地）

| 文件 | 职责 |
| --- | --- |
| [Cargo.toml](../../Cargo.toml) | Cargo Workspace 配置，聚合 `colophon-core`、`colophon-cli` 与 `colophon-ffi` |
| [schema.rs](../../crates/colophon-core/src/schema.rs) | v2 配置数据模型（`style` / `profile` / `job`）、TOML/JSON 编解码与严格 `deny_unknown_fields` |
| [validation.rs](../../crates/colophon-core/src/validation.rs) | 全量聚合校验与跨对象物理单位（`mm`/`pt` 仅限 `print`）规则 |
| [geometry.rs](../../crates/colophon-core/src/geometry.rs) | `Print` / `Social` / `Video` / `Original` 几何求解器、有效 DPI 与非阻断告警结构 |
| [presets.rs](../../crates/colophon-core/src/presets.rs) | 内置 4 套输出规格与 3 套专业视觉样式预设及文件引用解析 |
| [metadata.rs](../../crates/colophon-core/src/metadata.rs) | `kamadak-exif` 读取格式化与 `little_exif` 方向重置/隐私剥离策略 |
| [color.rs](../../crates/colophon-core/src/color.rs) | `moxcms` 纯 Rust ICC 色彩空间转换（`srgb` / `preserve` / `custom`） |
| [imaging.rs](../../crates/colophon-core/src/imaging.rs) | EXIF 自动旋转加载、`fast_image_resize` Lanczos3 缩放、可分离高斯模糊、`tiny-skia` 圆角与真 alpha 投影 |
| [elements.rs](../../crates/colophon-core/src/elements.rs) | 模板插值与缺失省略、`cosmic-text` 多字重排版与文字阴影、`resvg` SVG 品牌 Logo 着色、分割线与渲染包围盒返回 |
| [export.rs](../../crates/colophon-core/src/export.rs) | JPEG / PNG / WEBP / TIFF 导出、JFIF 与 PNG `pHYs` DPI 写入、ICC 嵌入与 JPEG 二分体积限制 |
| [pipeline.rs](../../crates/colophon-core/src/pipeline.rs) | 单图导出、同内核缩略图预览与 `rayon` 可取消并行 `(图片 × 规格)` 批处理编排 |
| [main.rs](../../crates/colophon-cli/src/main.rs) | 原生 `colophon` CLI（`presets`、`validate`、`inspect-layout`、`render`、`run`） |
| [core.rs](../../crates/colophon-ffi/src/api/core.rs) | `flutter_rust_bridge` v2 桥接接口（图片缓存、布局检视、缩略图预览、v2 TOML/JSON 读写与流式可取消批处理） |

### 1.1 Flutter Windows 桌面工作台源码映射（阶段 2 已落地）

| 文件 | 职责 |
| --- | --- |
| [flutter_rust_bridge.yaml](../../app/flutter_rust_bridge.yaml) | `flutter_rust_bridge_codegen` 配置（`colophon-ffi` → `app/lib/src/rust/`） |
| [main.dart](../../app/lib/main.dart) | 桌面工作台入口、三栏状态编排、120ms 预览防抖、配置导入导出与批处理流控制 |
| [colophon_bridge.dart](../../app/lib/src/bridge/colophon_bridge.dart) | `ColophonBridge` 抽象接口与 `FrbColophonBridge` 默认实现（便于 Widget 测试注入 Fake） |
| [file_picker_service.dart](../../app/lib/src/services/file_picker_service.dart) | 基于 `file_selector` 的照片、目录、SVG 与 v2 配置读写对话框封装 |
| [style_editor_model.dart](../../app/lib/src/models/style_editor_model.dart) | v2 `StyleBody` JSON 不可变编辑模型与拖拽像素偏移向 `ratio`/`px`/`mm`/`pt` 换算写回 |
| [photo_list_sidebar.dart](../../app/lib/src/widgets/photo_list_sidebar.dart) | 左侧照片队列管理栏（添加照片、导入目录、清空与选中） |
| [preview_canvas.dart](../../app/lib/src/widgets/preview_canvas.dart) | 同内核缩略图预览画布、输出尺寸/有效 DPI/EXIF/告警提示条与元素拖拽覆盖层 |
| [inspector_panel.dart](../../app/lib/src/widgets/inspector_panel.dart) | 右侧三页签检查器（样式与规格、文案与 Logo 编辑、多规格并发导出与进度/取消） |

### 2. 容器与渲染一致性

目标架构将图像处理、几何求解、排版、色彩管理、EXIF 策略与批量导出全部下沉到纯 Rust 核心库 `colophon-core`，上层同时提供原生 CLI 与 Flutter 全端应用：

```mermaid
flowchart TB
    subgraph clients["交互入口"]
        cli["colophon-cli (原生命令行)"]
        flutter["Flutter 全端界面 (桌面 / 移动 / HarmonyOS)"]
    end

    subgraph core["colophon-core (纯 Rust 统一核心)"]
        schema["v2 Schema 解析与严格校验 (TOML / JSON)"]
        norm["输入规范化 (EXIF 方向校正 / 元数据 / ICC)"]
        geom["几何求解器 (Print / Social / Video / Original)"]
        render["排版与渲染 (缩放 / SVG Logo / 阴影 / 文字)"]
        export["色彩转换、EXIF 策略与并发导出"]
    end

    cli -->|"直接调用"| schema
    flutter -->|"flutter_rust_bridge"| schema
    schema --> norm --> geom --> render --> export
```

- **单一渲染内核**：界面预览时将缩略图交给 `colophon-core` 的同一套布局与渲染管线生成，避免出现前端 Canvas 与后端渲染引擎两套坐标/字体测量偏差。
- **低成本保留 CLI**：`colophon-cli` 是 `colophon-core` 的薄命令行封装，直接编译为原生单文件可执行程序，不再依赖 Python 运行时或 PyInstaller。
- **零 C/C++ 强依赖倾向**：为降低多端交叉编译阻力，阶段 1 优先评估纯 Rust 组件（如 `fast_image_resize`、`moxcms`、`resvg` + `tiny-skia`、`cosmic-text`、`rayon` 等）。具体 crate 选型以阶段 1 实测结果为准。

### 3. 三层正交处理管线

为避免同一套视觉样式在打印、流媒体分享和视频三个场景下重复维护配置，核心处理模型拆为三个正交层：

```text
输入规范化              视觉样式 / 印记模板 (Style)           输出规格 (OutputProfile)
- EXIF 方向校正   ×   - 四边独立边距（支持不对称底栏）    ×   - Print（物理尺寸 + DPI + 告警）
- EXIF 元数据解析     - 背景（纯色 / 模糊）                   - Social（长边上限 + sRGB + 去 EXIF）
- ICC 色彩识别        - 照片效果（圆角 / 真 alpha 投影）       - Video（精确像素 W×H + 帧间对齐）
                      - 多元素槽位（文字 / SVG Logo / 分割线） - Original（可选：原像素外扩母版）
```

### 4. 多平台分发与 HarmonyOS 退路

- **目标范围**：Windows / macOS / Linux / iOS / Android + HarmonyOS；若移动端或 HarmonyOS 遇到不可逾越的阻塞，可回退至桌面三端。
- **HarmonyOS 策略**：Rust 官方已将 `aarch64-unknown-linux-ohos` 列为 Tier-2 目标，`colophon-core` 可直接编译为鸿蒙 `.so`。界面层优先依赖 OpenHarmony SIG 维护的 Flutter 适配分支与 DevEco Studio 打包 `.hap`；若适配链出现阻塞，可在不重写 `colophon-core` 的前提下改用 ArkTS + `ohos-rs` 接入同一核心库。

## 四、关联文档

- 当前任务与阶段 1 清单：[TODO.md](../../TODO.md)
- 后续里程碑与 Backlog：[roadmap.md](../roadmap.md)
- v2 配置与输出规格契约：[spec-2026-12-27-config-schema.md][spec-v2]
- 需求与技术栈讨论原文：[requirement-2026-12-27-redesign-and-phases.md](../discussions/requirement-2026-12-27-redesign-and-phases.md)
- 品牌与命名讨论原文：[design-2026-12-27-brand-identity.md](../discussions/design-2026-12-27-brand-identity.md)
- 历史原型记录：[milestone-2026-12-27-python-cli-and-tauri-prototype.md](../archive/milestone-2026-12-27-python-cli-and-tauri-prototype.md)

[index]: index.md
[spec-v2]: ../specs/spec-2026-12-27-config-schema.md
[roadmap]: ../roadmap.md
