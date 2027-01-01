# 本地开发与协作规范

[返回技术入口][index]

核对基线：`0.2.0-dev`（`dev` 分支提交 `6be7448`）。本文档集中维护本仓库的本地开发环境前提、测试分层、素材规范、注释语言与 Git 协作/版本约定。

## 一、本地开发与验证

### 1. Rust 核心库与原生 CLI 工具链

当前工作区包含 `crates/colophon-core`、`crates/colophon-cli` 与 `crates/colophon-ffi`，已在本机核实就绪：

- `rustc 1.101.0` / `cargo 1.101.0`（`stable-x86_64-pc-windows-msvc`）
- Visual Studio Build Tools 2026（含 VC 工具链）

常用校验命令（多平台 CI 在 `.github/workflows/ci.yml` 中以 `-D warnings` 严格执行）：

```powershell
cargo test --workspace
cargo clippy --workspace --all-targets -- -D warnings
```

### 2. Flutter 跨桌面端工具链与本地发布打包

当前 `app/` 已配置 Windows（`app/windows/`）、macOS（`app/macos/`）与 Linux（`app/linux/`）三端桌面宿主工程；Windows 桌面端已在本机通过 Scoop 安装并核实就绪：

- Flutter `3.50.4`（channel stable）/ Dart `3.14.4`
- 已启用 `enable-windows-desktop` 与 Windows 开发者模式（供 Cargokit 与 `file_selector` 符号链接使用）
- Visual Studio 生成工具 2026（`18.5.2`）与 Windows 10 SDK（`10.0.26100.0`）

常用联调与验证命令：

- 修改 `crates/colophon-ffi/src/api/` 后，在 `app/` 运行 `flutter_rust_bridge_codegen generate` 重新生成绑定（不手改 `app/lib/src/rust/`）。
- 先构建 `cargo build -p colophon_ffi`（生成供 FFI 冒烟测试加载的动态库），再在 `app/` 运行：

```powershell
flutter analyze
flutter test
flutter build windows --debug
```

- 本地构建并冒烟测试 Windows x64 便携发布包（原生 `colophon.exe` + Flutter 桌面 ZIP + `SHA256SUMS.txt`）可运行 [scripts/package-windows-release.ps1](../../scripts/package-windows-release.ps1)（注意避免超长 `MAX_PATH` 仓库路径触发 MSVC/Cargokit 链接限制）；macOS 与 Linux 的桌面构建与发布打包由 [release.yml](../../.github/workflows/release.yml) 矩阵承担。
- Android SDK / NDK、Apple 签名证书、Windows 代码签名证书与 OpenHarmony Flutter 工具链留待外部环境就绪后按需接入。

### 3. 冻结 Python 原型环境（`v0.1.0-python-prototype`）

冻结 Python CLI 推荐使用 `uv` 管理虚拟环境与依赖（也兼容标准库 `venv`）：

```powershell
uv venv
uv pip install -e .
python -m unittest discover -s tests
```

Windows 旧版 PyInstaller 打包记录见 [Windows CLI 打包验证](packaging.md)；Tauri 原型运行方式见 [Tauri GUI 技术原型](gui-prototype.md)。

## 二、文档维护与双语约定

- 根目录双语入口采用英文 `README.md` / `CHANGELOG.md` 与中文正式译文 `README.zh-CN.md` / `CHANGELOG.zh-CN.md`；当公共事实或版本变更记录更新时，中英文版本需同步维护，保持同等信息量。
- 内部技术文档、契约、规划与讨论默认使用中文。
- 文档重构、迁移或里程碑文档同步节点后，优先运行 `project-docs` 技能的 `audit_docs.py` 检查断链、锚点、技术文档源码路径、`CLAUDE.md` 引用与孤儿文档。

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

## 五、Git 分支、版本同步与提交约定

- **分支纪律**：`main` 仅保留正式发布态与不可变 `vX.Y.Z` tag；日常开发在 `dev` 进行，大改动或并行任务按需从 `dev` 拉特性分支（`feat/*`、`fix/*`、`refactor/*`）或 `git worktree` 完成后合回 `dev`。新克隆仓库可执行 `git config core.hooksPath .githooks` 启用主分支 `pre-commit` 防护钩子；准备发版时显式调用 `git-release-standard` 执行只读预检与发布清单。
- **单一版本源**：`Cargo.toml` 的 `[workspace.package].version` 是唯一版本源，`crates/*/Cargo.toml` 通过 `version.workspace = true` 继承，`app/pubspec.yaml` 由 [scripts/sync-version.py](../../scripts/sync-version.py) 同步为 `<semver>+<build_number>`（`pyproject.toml` 冻结于 `v0.1.0-python-prototype`，不参与同步）。常用命令：

```powershell
python scripts/sync-version.py --check
python scripts/sync-version.py --set 0.2.0 --build-number 1
```

- **变更记录**：在 `dev`（或特性分支）引入用户可感知变更时，同步追加到 `CHANGELOG.md` 与 `CHANGELOG.zh-CN.md` 的 `## [Unreleased]` 节下。
- **资产与提交**：版本演进交给 Git commit 和 tag，不创建 `v0.5.py` 等带版本号脚本；保留 `legacy/`；不提交原始工作照片、生成输出、缓存、虚拟环境与构建产物。提交信息遵循 Conventional Commits（`type(scope): concise summary`），每个 body bullet 独立换行（命令行使用多个 `-m` 参数），提交后用 `git log -1 --format=full` 核验。

[index]: index.md
