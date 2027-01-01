# 当前工作

### 当前里程碑：阶段 3：多端扩展与发布流程

目标：建立规范化的版本、变更记录与自动化 CI/Release 流程，将工作台扩展至 macOS / Linux 桌面并完成移动端就绪的响应式布局与存储抽象，同时保持文档与代码现状一致。
完成条件：完成下方近期可落地任务（文档重构、SemVer 与双语 CHANGELOG、`ci.yml`/`release.yml` 与 Windows 便携发布打包、macOS/Linux 桌面宿主、响应式窄屏界面与媒体存储抽象），并通过对应平台的自动化测试、构建与视觉核验；依赖外部环境/签名证书/专用工具链的事项明确顺延至独立追踪区块。
关联文档：[架构说明][arch] · [本地开发与协作规范][dev] · [路线图][roadmap] · [变更记录][changelog]

#### 近期可落地任务

- [x] 按 `project-docs` 审查并重构项目文档体系（同步技术文档基线、补全源码映射与边界、消除孤儿告警）
  - 验证：已更新 `docs/tech/`、`TODO.md`、`docs/roadmap.md` 与 `AGENTS.md`，`audit_docs.py` 全库扫描无错误无告警。
- [x] 接入 `git-release-standard` 分支与发版规范（单源 SemVer、双语 `CHANGELOG`、`AGENTS.md` 常驻红线）
  - 验证：已以 `Cargo.toml` 为唯一版本源对齐至 `0.2.0-dev` / `0.2.0-dev+1`，新增 `scripts/sync-version.py` 与双语 `CHANGELOG`，通过 `--check` 与 `check_release_readiness.py`。
- [x] 升级多平台 CI 流水线并落地发布构建与 Windows 便携打包脚本
  - 验证：已升级 `.github/workflows/ci.yml` 并新增 `.github/workflows/release.yml` 与 `scripts/package-windows-release.ps1`，YAML / PowerShell 5.1 校验及本机 Windows 便携打包冒烟测试通过。
- [x] 补齐 macOS / Linux Flutter 桌面宿主工程并完成跨平台 Rust / Dart 核查
  - 验证：已生成配置 `app/macos/` 与 `app/linux/`（统一 `Laxpud Colophon` / `com.laxpud.colophon`、macOS 12.0 权限与 Cargokit 对齐），清零 19 条 `cargo clippy --workspace --all-targets` 告警并同步 `app/analysis_options.yaml`。
- [x] 落地移动端就绪的响应式窄屏/竖屏布局与媒体存储抽象层
  - 验证：已新增 `MediaStorageService` / `StorageCapabilities`、`< 960px` 紧凑竖屏布局与跨平台字体/快捷键适配，通过 `app/test/responsive_and_platform_test.dart` 及宽/窄/平板 5 组截图视觉验收。
- [x] 核对并同步本里程碑影响的项目文档
  - 验证：已同步双语 `CHANGELOG`、`docs/tech/` 源码映射与 `TODO.md`，`audit_docs.py --strict`、`check_release_readiness.py --strict` 与 `sync-version.py --check` 全部通过。

#### 延后项（依赖外部环境、签名证书或专用工具链）

- [ ] Android SDK / NDK 环境配置、系统相册读写实现与真机/模拟器打包验证
- [ ] iOS / macOS Apple 开发者签名、公证（Notarization）与分发包构建
- [ ] Windows 代码签名证书接入与安装器签名
- [ ] HarmonyOS NEXT 适配（OpenHarmony Flutter 工具链与 DevEco Studio `.hap` 构建；若适配链阻塞则回退评估 ArkTS + `ohos-rs` 方案）

### 下一个里程碑：外部环境依赖的移动真机发布、签名与 HarmonyOS NEXT

见[路线图][next]。

[arch]: docs/tech/architecture.md
[dev]: docs/tech/development.md
[roadmap]: docs/roadmap.md
[changelog]: CHANGELOG.zh-CN.md
[next]: docs/roadmap.md#后续里程碑
