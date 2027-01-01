[English][en] | **简体中文**

# 变更记录

面向用户的公开变更记录，按版本倒序排列。

## [Unreleased]

### 破坏性变更

- 引入 **Laxpud Colophon** v2 配置契约（`schema_version = 2`），拆分为 `style`、`profile`、`job` 三类 TOML/JSON 文档，启用严格未知键拒绝（`deny_unknown_fields`）与显式单位结构（`ratio`、`px`、`mm`、`pt`）。v2 不向下兼容已冻结 `v0.1.0-python-prototype` 的 v1 字段（`layout_mode`、`frame_mode`、`*_mm` / `*_relative`）；既有 v1 用户可继续使用 `python -m spud_imprint`，或切换至原生 `colophon` CLI 及内置 v2 预设（`colophon presets`）。

### 新增

- **纯 Rust 核心库（`colophon-core`）与原生 CLI（`colophon`）**：
  - 落地三层正交渲染管线（输入规范化 × 视觉样式 × 输出规格），支持 `print`（物理毫米 + DPI + 有效 DPI 告警）、`social`（长边上限 + sRGB + 敏感 EXIF 剥离 + JPEG 体积二分逼近）、`video`（精确像素帧）与 `original` 四类输出规格。
  - 落地纯 Rust 图像、色彩与排版管线：EXIF 自动方向校正、Lanczos3 缩放（`fast_image_resize`）、ICC 色彩空间转换（`moxcms`）、多字重排版（`cosmic-text`）、SVG 品牌 Logo 渲染（`resvg`）、圆角与真 alpha 投影（`tiny-skia`）及多线程并行批处理（`rayon`）。
  - 提供原生 `colophon` 子命令：`presets`、`validate`、`inspect-layout`、`render`、`run`（支持 `--dry-run`、`--set KEY=VALUE`、`--logos-dir` 与多规格一次批量导出）。
  - 内置 5 套输出规格预设（`print-4x6-300dpi`、`print-canon-kp108in-300dpi`、`print-a4-300dpi`、`social-2048-srgb`、`video-4k-16x9`）与 4 套视觉样式预设（`gallery-bottom-bar`、`minimal-white`、`postcard-date-overlay`、`blurred-poster`）。
- **跨平台 Flutter 工作台（`app/` + `colophon-ffi`）**：
  - 支持同内核实时缩略图预览、预览分辨率切换、全屏查看、输出尺寸/有效 DPI/EXIF/告警状态条，以及覆盖 `frame` 与 `photo` 区域的元素拖拽微调。
  - 提供可视化样式、文字元素与 SVG Logo 编辑器、可搜索系统字体选择器、撤销/重做、带注释的 v2 TOML 查看器、TOML/JSON 配置导入导出，以及可取消的流式多规格批量导出。
  - 增强水印可读性：逐字自动反色对比度、羽化半透明衬底（scrim）、文字描边、柔光轮廓光晕，以及可自定义的 EXIF 日期格式占位符。
  - 补齐 macOS（`app/macos/`）与 Linux（`app/linux/`）桌面宿主工程（统一 `Laxpud Colophon` / `com.laxpud.colophon`、macOS 12.0 目标与用户选择文件读写权限、Cargokit 集成），并完善 Windows 宿主程序元数据。
  - 新增 `< 960px` 响应式窄屏/竖屏布局（照片队列抽屉、切图切换条、可折叠检查器与 Material 3 底部导航栏）、跨平台 UI/等宽字体与撤销/重做快捷键提示，以及面向移动端相册适配预留的 `MediaStorageService` / `StorageCapabilities` 存储抽象层。
- **CI、发布流水线与版本规范**：
  - 升级 `.github/workflows/ci.yml`，覆盖单源版本一致性检查、Python 原型测试、Windows/Linux/macOS 三端 Rust `test` 与 `clippy --all-targets -- -D warnings`，以及 Flutter `analyze` 与实时 FFI `test`。
  - 新增 `.github/workflows/release.yml`（支持 `v*` Tag 触发与手动演练的多平台 CLI/桌面构建、`SHA256SUMS.txt` 校验和、可选签名钩子与 Draft GitHub Release）以及 PowerShell 5.1 本地 Windows 便携打包脚本 `scripts/package-windows-release.ps1`（ZIP 打包、校验和与解压冒烟测试）。
  - 新增单源版本同步与校验脚本 `scripts/sync-version.py`（支持 `--check`、`--tag`、`--print`、`--set`），以 `Cargo.toml` 的 `[workspace.package].version` 为唯一版本源并同步 `app/pubspec.yaml`。
  - 建立根目录双语变更记录（`CHANGELOG.md` 与 `CHANGELOG.zh-CN.md`）以及 `main` + `dev` 分支开发纪律。

### 调整

- 更新「明信片白边日期印（`postcard-date-overlay`）」内置与 TOML 默认日期水印参数为欧美画廊格式（`{date:%b %d, %Y}`）、中等字重（`500`）、字号 `4.0%` 与字距 `0.3%`，同时保留 6.5% 出血补偿白边与柔和阴影可读性保护。
- 优化 Flutter 桌面工作台右侧属性检查器：全部参数滑块采用 Lightroom 风格交互——点击以简洁高亮框激活滚轮微调（不触发外层滚动）、双击圆形滑块手柄恢复默认值、固定外框不变形的右上角内联数值编辑以及两侧 `-`/`+` 步进按钮；统一可读性保护、亮暗自动反色、定位基准、对齐及快捷位置按钮的边框、高度与 12px 字号风格；调淡输入框提示文字颜色以区分占位提示与实际输入内容。
- 将左侧照片队列升级为内存限流（≤128px）真实照片缩略图预览，支持平滑淡入与缺失/异常路径回退。
- 将当前开发版版本号统一对齐为 `0.2.0-dev`（`Cargo.toml`）与 `0.2.0-dev+1`（`app/pubspec.yaml`）；`pyproject.toml` 保持 `0.1.0` 冻结于旧版 Python 原型基线。
- 整理项目文档结构至 `docs/`（`docs/tech/`、`docs/specs/`、`docs/discussions/`、`docs/archive/`），并建立根目录双语 `README.md` 与 `README.zh-CN.md`。

### 修复

- 保持检查器滑块、分段/快捷按钮与照片队列侧栏在选中、激活及内联数值编辑态下恒定使用 `FontWeight.w400` 与一致的 `Microsoft YaHei UI` 字体参数，修复 Windows DirectWrite 字重切换引发的字体回退变形与编辑态基线偏移。
- 清零 `colophon-core` 源码与集成测试中的全部 `cargo clippy --workspace --all-targets` 告警，使多平台 CI 可无告警执行 `-D warnings`。

## [0.1.0-python-prototype] - 2026-06-08

已冻结参考基线（`v0.1.0-python-prototype`，提交 `e4fe2c7`）。

### 新增

- Python + Pillow 批量画框与 EXIF 水印命令行工具（`spud-imprint` / `python -m spud_imprint`），提供 `batch`、`preview`、`validate-config` 子命令与 `--dry-run` 预演模式。
- v1 TOML 配置模型与内置模板（`classic`、`minimal`、`poster-16x9`），支持模糊背景、圆角、阴影与 JPEG DPI 保留。
- Windows x64 PyInstaller one-dir 打包脚本（`scripts/build-windows.ps1`）与自动冒烟测试。
- 最小 Tauri 2 + React 桌面原型（`gui/`），通过调用 Python CLI 执行批处理。

[en]: CHANGELOG.md
