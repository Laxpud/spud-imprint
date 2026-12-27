# AGENTS.md

继续项目任务前先读取 `TODO.md` 当前里程碑与相关条目；技术现状与目标架构以 `docs/tech/architecture.md` 为准（当前源码 `src/spud_imprint/` 与 `gui/` 已打 tag `v0.1.0-python-prototype` 冻结作为参考实现，后续按 **Laxpud Colophon** 的纯 Rust 核心 + Flutter 跨端界面原地演进）。

## 按改动类型阅读

| 改动类型 | 先读 |
| --- | --- |
| 公共用法或对外介绍 | `README.md`、`README.zh-CN.md`、`docs/usage.md` |
| v1 CLI 参数与 TOML 配置契约 | `docs/reference.md` |
| v2 配置与输出规格契约 | `docs/specs/spec-2026-12-27-config-schema.md` |
| 架构、模块映射、本地开发与测试规范 | `docs/tech/index.md`（及 `architecture.md`、`development.md`） |
| 当前进度与未来安排 | `TODO.md`、`docs/roadmap.md` |
| 需求/品牌讨论与历史归档 | `docs/discussions/`、`docs/archive/` |

## 项目硬边界

- **语言规则**：代码标识符、模块名、CLI 命令、终端输出、日志、异常消息和配置键使用英文；AI 代理新增或编辑 Python 注释和 docstring 时使用中文（仅约束 AI 代理，不强制人类贡献者）。默认文档使用中文，根目录双语 README 保持英文 `README.md` 与中文 `README.zh-CN.md` 同步。
- **README 严格保护**：
  - 修改公开内容导致与 README 已有内容产生冲突时，仅同步修正双语 README（`README.md` 与 `README.zh-CN.md`）中受影响的已有内容，使其与公共事实对齐；无冲突不顺带修改。未经用户明确授权，不新增内容；删除任何 README 现有内容前须征得用户同意。
  - 本次改动产生值得补充或调整的 README 内容时，主动沿用现有章节、格式和语气提出具体修改草案，说明位置与理由，并询问是否同步更新双语 README；确认前不写入，不仅等待用户提出要求。
- **基线与核心边界**：改动冻结基线 Python CLI 时保持子命令、退出码、终端输出与 `--dry-run` 语义稳定，图像处理逻辑留在 `src/spud_imprint/pipeline.py` 及下游核心模块，不要塞进 CLI。修改架构、模块职责、CLI/核心边界或文档入口时，同步检查并更新 `docs/tech/architecture.md` 与本文件。
- **资产与版本边界**：禁止创建 `v0.5.py` 等带版本号脚本文件，统一使用 Git commit 与 tag 管理版本；保留 `legacy/` 作为历史参考；禁止提交真实照片、`local/`、生成输出、缓存、构建产物或虚拟环境。小型、脱敏、可自由分发的测试素材放在 `tests/fixtures/`。
- **验证要求**：改动 Python 代码提交前运行 `python -m unittest discover -s tests`；改动 Rust 代码提交前运行 `cargo test --workspace`；改动文档提交前运行 `agent-docs-maintainer` 的 `audit_docs.py` 检查断链、锚点、源码路径、`CLAUDE.md` 引用与孤儿文档。
- **Git 提交**：完成一轮文件改动后默认检查状态、运行适用校验，并仅暂存本轮相关文件自动提交（用户要求暂不提交或先人工检查时除外）。提交信息使用 Conventional Commits（`type(scope): concise summary`），每个 body bullet 必须独立换行（命令行使用多个 `-m` 参数，禁止多 bullet 写进同一个 `-m` 字符串）；提交后用 `git log -1 --format=full` 核验格式。
