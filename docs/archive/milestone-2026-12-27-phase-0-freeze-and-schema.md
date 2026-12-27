# 历史归档：阶段 0：冻结旧原型与定义契约

- **归档日期**：2026-12-27
- **未完成项去向**：
  - `在本机安装并验证 Flutter SDK 开发环境`：按原计划顺延至[路线图阶段 2](../roadmap.md#阶段-2flutter-桌面工作台windows-优先)。

---

### 当前里程碑：阶段 0：冻结旧原型与定义契约

目标：冻结 Python + Tauri 旧原型基线，定稿 Laxpud Colophon 下一阶段的目标架构、路线图与语言无关的 v2 配置契约，并准备后续本地开发工具链。
完成条件：旧原型 tag、v2 Schema 规格、更新后的架构说明与路线图已落盘；本机 Rust 工具链就绪后即可启动阶段 1。
关联文档：[v2 Schema 规格][schema-v2] · [架构说明][arch] · [技术文档][tech] · [需求讨论][disc-req] · [品牌讨论][disc-brand]

- [x] 为旧 Python CLI 与 Tauri 原型打里程碑 tag `v0.1.0-python-prototype`（指向 `e4fe2c7`）
- [x] 定稿语言无关的 v2 配置与输出规格 Schema（[spec-2026-12-27-config-schema.md][schema-v2]）
- [x] 归档旧原型任务并更新架构说明、项目路由与路线图（[架构说明][arch]、[路线图][roadmap]、[AGENTS.md][agents]）
- [x] 在本机安装并验证 Rust（`rustup` / `cargo`）开发环境
  - 验证：已确认 `rustc 1.101.0`、`cargo 1.101.0`（`stable-x86_64-pc-windows-msvc`）可用。
- [x] 按 `agent-docs-maintainer` 规范重构并审计项目文档（`docs/tech/`、`docs/reference.md`、`docs/usage.md`、`AGENTS.md`、`CLAUDE.md`）
- [ ] 在本机安装并验证 Flutter SDK 开发环境（可在进入阶段 2 前由用户执行）

### 下一个里程碑：阶段 1：Rust 核心库与原生 CLI

见[路线图][next]。

[schema-v2]: ../specs/spec-2026-12-27-config-schema.md
[arch]: ../tech/architecture.md
[tech]: ../tech/index.md
[roadmap]: ../roadmap.md
[agents]: ../../AGENTS.md
[disc-req]: ../discussions/requirement-2026-12-27-redesign-and-phases.md
[disc-brand]: ../discussions/design-2026-12-27-brand-identity.md
[next]: ../roadmap.md#阶段-2flutter-桌面工作台windows-优先
