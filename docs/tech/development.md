# 本地开发与协作规范

[返回技术入口][index]

核对基线：`v0.1.0-python-prototype`（提交 `e4fe2c7`）。本文档集中维护本仓库的本地开发环境前提、测试分层、素材规范、注释语言与 Git 协作约定。

## 一、本地开发与验证

### 1. 冻结 Python 原型环境（`v0.1.0-python-prototype`）

推荐使用 `uv` 管理本项目的 Python 虚拟环境和依赖（也兼容标准库 `venv`）：

```powershell
uv venv
uv pip install -e .
```

推荐 `uv` 的原因：

- 创建虚拟环境和安装依赖速度快，适合接入 CI 和自动化脚本。
- 不改变 Python 包结构，仍然兼容普通 `pip` 和 `venv`。
- 仅作为开发工具偏好，不是终端用户运行时依赖。

默认单元测试命令：

```powershell
python -m unittest discover -s tests
```

Windows CLI 打包与冒烟验证见 [Windows CLI 打包验证](packaging.md)；Tauri 原型运行方式见 [Tauri GUI 技术原型](gui-prototype.md)。

### 2. 阶段 1 Rust 工具链（已核实就绪）

本机已核实安装以下工具链，可用于阶段 1 初始化 `colophon-core` 与 `colophon-cli`：

- `rustc 1.101.0` / `cargo 1.101.0`
- 默认工具链：`stable-x86_64-pc-windows-msvc`
- 原生构建工具：Visual Studio Build Tools 2026（含 VC 工具链）

进入阶段 1 建立 Cargo Workspace 后，默认使用 `cargo test` 验证核心库与 CLI。

### 3. 阶段 2 Flutter 工具链（Windows 桌面端已核实就绪）

本机已通过 Scoop 安装并核实以下环境，可用于阶段 2 搭建 Windows 桌面端工作台：

- Flutter `3.50.4`（channel stable）/ Dart `3.14.4`
- 已启用 `enable-windows-desktop`
- Visual Studio 生成工具 2026（`18.5.2`）与 Windows 10 SDK（`10.0.26100.0`）已通过 `flutter doctor -v` 校验
- Windows 开发者模式（符号链接支持）已启用，供 Cargokit 与 `file_selector` 等桌面插件使用。
- 常用联调与验证命令：
  - 修改 `crates/colophon-ffi/src/api/` 后在 `app/` 运行 `flutter_rust_bridge_codegen generate`
  - `cargo test --workspace` 与 `cargo build -p colophon_ffi`（生成供 FFI 冒烟测试加载的 `target/debug/colophon_ffi.dll`）
  - 在 `app/` 运行 `flutter analyze`、`flutter test` 与 `flutter build windows --debug`
- Android SDK 留待阶段 3 移动端适配时按需安装。

## 二、文档维护与双语约定

- 根目录双语入口采用英文 `README.md` 与中文正式译文 `README.zh-CN.md`；当 README 公共事实发生实质变化时，中英文版本需同步维护，保持同等信息量。
- 内部技术文档、契约、规划与讨论默认使用中文。
- 文档重构、迁移或里程碑文档同步节点后，优先运行 `agent-docs-maintainer` 的 `audit_docs.py` 检查断链、锚点、技术文档源码路径、`CLAUDE.md` 引用与孤儿文档。

## 三、代码注释与命名语言

- 代码标识符（变量名、函数名、类名、模块名）、配置键名、CLI 命令、日志、异常消息和终端输出使用英文，保持接口通用性。
- 人类贡献者可按习惯使用中文或英文注释，保持同一文件内风格一致。
- AI 助手新增或修改 Python 代码时，应使用中文注释和中文 docstring；这不是对人类贡献者的强制要求。
- 注释遵循 PEP 8 / PEP 257，优先解释数据流、坐标计算、图像模式转换、配置含义和非显然边界，不写复述简单赋值的噪声注释。

示例：

```python
def mm_to_px(self, mm):
    """将毫米转换为像素，换算依据是原始照片的 DPI。"""
    return int(mm * self.original_dpi / 25.4)
```

## 四、测试分层与测试素材

- **单元测试**：使用程序生成的小图片和临时目录，验证纯逻辑与小范围图像处理。
- **fixture 测试**：用于验证固定 EXIF、字体或特殊图片模式等稳定样例。
- **手动真实照片测试**：大图、性能与真实照片批处理放在被 Git 忽略的本地目录，不进入默认快速测试集：

```text
local/real-tests/input/
local/real-tests/output/
```

真实照片体积大、可能包含设备/时间/位置等隐私 EXIF，也可能涉及版权授权，因此禁止直接提交。允许提交到 `tests/fixtures/` 的素材必须满足：体积小（建议小于 200 KB）、已脱敏、来源清楚且可自由分发。现有合成 fixture 说明见 [tests/fixtures/README.md](../../tests/fixtures/README.md)。

## 五、Git 管理

- 版本演进交给 Git commit 和 tag，不再创建 `v0.5.py` 这类带版本号的脚本文件。
- 旧实现保留在 `legacy/` 中作为迁移参考。
- 原始工作照片、生成输出、缓存、虚拟环境与构建产物不提交。
- 提交信息遵循 Conventional Commits（`type(scope): concise summary`），每个 body bullet 独立换行（命令行提交使用多个 `-m` 参数），提交后用 `git log -1 --format=full` 核验。
- 修改 Python 代码提交前至少运行 `python -m unittest discover -s tests`；修改文档提交前运行文档审计脚本。

[index]: index.md
