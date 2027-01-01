# 架构说明

[返回技术入口][index]

- **核对基线**：`0.2.0-dev`（`dev` 分支提交 `6be7448`，阶段 3 近期任务已落地；外部环境依赖项顺延）
- **文档范围**：说明当前已落地的 Laxpud Colophon（Rust 核心/原生 CLI/FFI + Windows/macOS/Linux Flutter 工作台 + 多平台 CI/Release 流水线）架构与源码映射、后续移动端/HarmonyOS 扩展方向，以及仓库内保留的冻结参考基线（`v0.1.0-python-prototype` Python CLI + Tauri 2 原型）。

## 一、系统上下文（C4 L1）

系统面向的核心使用场景一致：摄影师或用户传入已经后期好的照片及样式/规格配置，导出用于打印、流媒体分享或视频制作的成品图像，并在分辨率不足、字段缺失等情况下收到非阻断告警。

```mermaid
flowchart LR
    user["摄影师 / 用户"] -->|"传入后期照片与配置"| system["Laxpud Colophon / Spud Imprint"]
    system -->|"导出成品与告警报告"| output["打印 / 流媒体 / 视频成品"]
```

## 二、当前主架构（Laxpud Colophon：Rust 核心 + Flutter 工作台，C4 L2/L3）

> **实现状态**：纯 Rust 核心库 `colophon-core`、原生 CLI `colophon-cli`、FFI 桥接层 `colophon-ffi`、Flutter 跨桌面宿主（Windows / macOS / Linux）与 `< 960px` 移动端就绪响应式布局/媒体存储抽象，以及多平台 CI / Release 流水线与 Windows 便携打包脚本均已落地；依赖外部 SDK / 签名证书的真机发布与 HarmonyOS NEXT 顺延追踪（进度见 [TODO.md](../../TODO.md)）。配置契约见 [v2 Schema 规格][spec-v2]。

### 1. 容器关系与渲染一致性

图像处理、几何求解、排版、色彩管理、EXIF 策略与批量导出全部下沉到纯 Rust 核心库 `colophon-core`，上层同时提供原生 CLI 与 Flutter 应用：

```mermaid
flowchart TB
    subgraph clients["交互入口"]
        cli["colophon-cli (原生命令行)"]
        flutter["Flutter 应用 (已配 Windows / macOS / Linux 桌面宿主与窄屏响应式布局；目标扩展至移动 / HarmonyOS)"]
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

- **单一渲染内核**：界面预览时将缩略图交给 `colophon-core` 的同一套布局与渲染管线生成，避免前端 Canvas 与后端导出引擎之间出现坐标、换行或字体测量偏差。
- **低成本原生 CLI**：`colophon-cli` 是 `colophon-core` 的薄命令行封装，直接编译为原生单文件可执行程序，不依赖 Python 运行时。
- **纯 Rust 零 C/C++ 强依赖**：核心管线采用纯 Rust 依赖（`fast_image_resize`、`moxcms`、`resvg`、`tiny-skia`、`cosmic-text`、`kamadak-exif`、`little_exif`、`rayon`），降低跨桌面与移动端交叉编译成本。

### 2. 三层正交处理管线

为避免同一套视觉样式在打印、流媒体分享和视频三个场景下重复维护配置，核心处理模型拆为三个正交层：

```text
输入规范化              视觉样式 / 印记模板 (Style)           输出规格 (OutputProfile)
- EXIF 方向校正   ×   - 四边独立边距（支持不对称底栏）    ×   - Print（物理尺寸 + DPI + 告警）
- EXIF 元数据解析     - 背景（纯色 / 模糊）                   - Social（长边上限 + sRGB + 去 EXIF）
- ICC 色彩识别        - 照片效果（圆角 / 真 alpha 投影）       - Video（精确像素 W×H + 帧间对齐）
                      - 多元素槽位（文字 / SVG Logo / 分割线） - Original（原像素外扩母版）
```

### 3. Rust 工作区、CI 与发布脚本源码映射

| 文件或目录 | 职责 |
| --- | --- |
| [Cargo.toml](../../Cargo.toml) | Cargo Workspace 配置与唯一版本源（`[workspace.package].version`），聚合 `colophon-core`、`colophon-cli` 与 `colophon-ffi` |
| [schema.rs](../../crates/colophon-core/src/schema.rs) | v2 配置数据模型（`style` / `profile` / `job`、`frame` 与 `photo` 区域、文字可读性选项）、TOML/JSON 编解码与严格 `deny_unknown_fields` |
| [validation.rs](../../crates/colophon-core/src/validation.rs) | 全量聚合校验与跨对象物理单位（`mm`/`pt` 仅限 `print`）规则 |
| [geometry.rs](../../crates/colophon-core/src/geometry.rs) | `Print` / `Social` / `Video` / `Original` 几何求解器、有效 DPI 与非阻断告警结构 |
| [presets.rs](../../crates/colophon-core/src/presets.rs) | 内置 5 套输出规格与 4 套专业视觉样式预设及文件引用解析 |
| [metadata.rs](../../crates/colophon-core/src/metadata.rs) | `kamadak-exif` 读取、日期与拍摄参数格式化及 `little_exif` 方向重置/隐私剥离策略 |
| [color.rs](../../crates/colophon-core/src/color.rs) | `moxcms` 纯 Rust ICC 色彩空间转换（`srgb` / `preserve` / `custom`） |
| [imaging.rs](../../crates/colophon-core/src/imaging.rs) | EXIF 自动旋转加载、`fast_image_resize` Lanczos3 缩放、可分离高斯模糊、`tiny-skia` 圆角与真 alpha 投影 |
| [elements.rs](../../crates/colophon-core/src/elements.rs) | 模板插值与缺失省略、`cosmic-text` 多字重排版与字体缓存、自动反色/羽化衬底/描边/柔光轮廓光晕、`resvg` SVG 品牌 Logo 着色、分割线与渲染包围盒返回 |
| [export.rs](../../crates/colophon-core/src/export.rs) | JPEG / PNG / WEBP / TIFF 导出、JFIF 与 PNG `pHYs` DPI 写入、ICC 嵌入与 JPEG 二分体积限制 |
| [pipeline.rs](../../crates/colophon-core/src/pipeline.rs) | 单图导出、同内核缩略图预览与 `rayon` 可取消并行 `(图片 × 规格)` 批处理编排 |
| [main.rs](../../crates/colophon-cli/src/main.rs) | 原生 `colophon` CLI（`presets`、`validate`、`inspect-layout`、`render`、`run`） |
| [core.rs](../../crates/colophon-ffi/src/api/core.rs) | `flutter_rust_bridge` v2 桥接接口（图片缓存、布局检视、缩略图预览、v2 TOML/JSON 读写与流式可取消批处理） |
| `crates/colophon-core/tests/`、`crates/colophon-cli/tests/` | Rust 核心库（schema/geometry/elements/pipeline）与原生 CLI 集成测试 |
| [sync-version.py](../../scripts/sync-version.py) | 单源 SemVer 同步与一致性校验脚本（`Cargo.toml` → `app/pubspec.yaml`） |
| [ci.yml](../../.github/workflows/ci.yml) | 多平台 CI 流水线（单源版本校验、Python 原型测试、Windows/Linux/macOS Rust 测试与 `clippy -D warnings`、Flutter 静态分析与实时 FFI 测试） |
| [release.yml](../../.github/workflows/release.yml) | 发布构建流水线（`v*` Tag 校验与手动 dry-run、多平台 CLI/桌面产物打包、`SHA256SUMS.txt`、可选签名钩子与 Draft GitHub Release） |
| [package-windows-release.ps1](../../scripts/package-windows-release.ps1) | PowerShell 5.1 本地 Windows x64 便携发布打包脚本（构建 CLI + Flutter 桌面产物、生成 ZIP 与 `SHA256SUMS.txt` 并执行解压冒烟测试） |

### 4. Flutter 工作台源码映射

| 文件或目录 | 职责 |
| --- | --- |
| [pubspec.yaml](../../app/pubspec.yaml)（脚手架默认说明：[app/README.md](../../app/README.md)） | Flutter 应用清单、依赖定义与派生版本号（由 `scripts/sync-version.py` 同步） |
| [analysis_options.yaml](../../app/analysis_options.yaml)、[flutter_rust_bridge.yaml](../../app/flutter_rust_bridge.yaml) | Dart 静态分析规则（排除构建目录、三端桌面宿主与 `rust_builder`）与 `flutter_rust_bridge_codegen` 配置（`colophon-ffi` → `app/lib/src/rust/`） |
| `app/windows/`、`app/macos/`、`app/linux/` | 三端桌面宿主工程（统一 `Laxpud Colophon` / `com.laxpud.colophon` 品牌、macOS 12.0 部署目标与用户文件读写权限、Cargokit 集成） |
| [main.dart](../../app/lib/main.dart) | 工作台入口、状态编排、宽/窄屏（`< 960px`）响应式布局切换（队列 Drawer、切图栏、可折叠检查器、底部导航栏）、120ms 预览防抖、撤销/重做、全屏预览与批处理流控制 |
| [colophon_bridge.dart](../../app/lib/src/bridge/colophon_bridge.dart) | `ColophonBridge` 抽象接口与 `FrbColophonBridge` 默认实现（便于 Widget 测试注入 Fake） |
| [media_storage_service.dart](../../app/lib/src/services/media_storage_service.dart)、[file_picker_service.dart](../../app/lib/src/services/file_picker_service.dart) | `MediaStorageService` / `StorageCapabilities` 跨端媒体与存储能力抽象（桌面基于 `file_selector` 保持兼容，预留移动端系统相册适配器） |
| [platform_ux.dart](../../app/lib/src/utils/platform_ux.dart) | `960px` 布局断点常量、Windows/macOS/Linux/移动端 UI 与等宽字体回退、平台快捷键修饰符与提示文案 |
| [style_editor_model.dart](../../app/lib/src/models/style_editor_model.dart) | v2 `StyleBody` JSON 不可变编辑模型与拖拽像素偏移向 `ratio`/`px`/`mm`/`pt` 换算写回 |
| [photo_list_sidebar.dart](../../app/lib/src/widgets/photo_list_sidebar.dart) | 照片队列管理栏（桌面侧栏与窄屏抽屉共用：添加照片、导入目录、清空与选中） |
| [preview_canvas.dart](../../app/lib/src/widgets/preview_canvas.dart) | 同内核缩略图预览画布、输出尺寸/有效 DPI/EXIF/告警提示条、参考虚线框与元素拖拽覆盖层 |
| [inspector_panel.dart](../../app/lib/src/widgets/inspector_panel.dart) | 三页签检查器（样式与规格、元素与 Logo 编辑、按 `StorageCapabilities` 门控的多规格并发导出与进度/取消） |
| [toml_commenter.dart](../../app/lib/src/utils/toml_commenter.dart)、[warning_formatter.dart](../../app/lib/src/utils/warning_formatter.dart) | 带注释的 v2 TOML 展示格式化与用户友好型告警文案转换 |
| `app/test/`（含 [responsive_and_platform_test.dart](../../app/test/responsive_and_platform_test.dart)） | Dart 单元测试、宽/窄/平板响应式与移动端能力门控 Widget 测试及跨 OS 实时 FFI 冒烟测试 |
| `app/lib/src/rust/`、`app/rust_builder/`（[胶水说明](../../app/rust_builder/README.md) · [Cargokit 工具说明](../../app/rust_builder/cargokit/build_tool/README.md)） | **生成/内嵌边界**：`flutter_rust_bridge_codegen` 生成的 Dart 绑定与 Cargokit 原生构建胶水（不手改） |

### 5. 多平台扩展方向与 HarmonyOS 退路（目标）

- **目标范围**：在已稳定的 Windows 桌面工作台基础上，扩展至 macOS / Linux 桌面、iOS / Android 移动端与 HarmonyOS NEXT；若移动端或 HarmonyOS 遇到不可逾越的阻塞，保持桌面三端主线不受影响。
- **HarmonyOS 策略**：Rust 官方已将 `aarch64-unknown-linux-ohos` 列为 Tier-2 目标，`colophon-core` 可直接编译为鸿蒙 `.so`。界面层优先依赖 OpenHarmony SIG 维护的 Flutter 适配分支与 DevEco Studio 打包 `.hap`；若适配链出现阻塞，可在不重写 `colophon-core` 的前提下改用 ArkTS + `ohos-rs` 接入同一核心库。

## 三、已冻结参考基线（`v0.1.0-python-prototype`，C4 L2/L3）

仓库保留 `v0.1.0-python-prototype`（提交 `e4fe2c7`）对应的 Python + Pillow 核心、Python CLI、Windows PyInstaller 打包脚本以及 `gui/` 下的 Tauri 2 + React/TS 最小批处理原型作为历史参考基线，不再叠加复杂排版或旧版 Schema 兼容逻辑。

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
| [tests/](../../tests/) | Python 原型单元测试与合成 EXIF fixture（覆盖 CLI、配置、校验、画布、元数据、文字与导出） |

## 四、关联文档

- 当前任务与活动里程碑：[TODO.md](../../TODO.md)
- 后续里程碑与 Backlog：[roadmap.md](../roadmap.md)
- 面向用户的变更记录：[CHANGELOG.zh-CN.md](../../CHANGELOG.zh-CN.md) · [CHANGELOG.md](../../CHANGELOG.md)
- v2 配置与输出规格契约：[spec-2026-12-27-config-schema.md][spec-v2]
- 需求与技术栈讨论原文：[requirement-2026-12-27-redesign-and-phases.md](../discussions/requirement-2026-12-27-redesign-and-phases.md)
- 品牌与命名讨论原文：[design-2026-12-27-brand-identity.md](../discussions/design-2026-12-27-brand-identity.md)
- 历史原型归档：[milestone-2026-12-27-python-cli-and-tauri-prototype.md](../archive/milestone-2026-12-27-python-cli-and-tauri-prototype.md)

[index]: index.md
[spec-v2]: ../specs/spec-2026-12-27-config-schema.md
[roadmap]: ../roadmap.md
