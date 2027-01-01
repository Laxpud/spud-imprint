# AGENTS.md

**Laxpud Colophon**（原名 Spud Imprint）是面向打印、流媒体分享与视频输出的批量照片画框与水印工具。仓库内同时保留已打 tag `v0.1.0-python-prototype` 冻结的 Python CLI 与 `gui/` Tauri 原型，以及已落地的 Rust 核心库/原生 CLI/FFI 层（`crates/colophon-core`、`crates/colophon-cli`、`crates/colophon-ffi`）与 Flutter 桌面工作台（`app/`）。

继续任务前先读 `TODO.md` 当前里程碑与相关条目；完成默认打勾，必要验证最多一句，不写过程日志。

## 按改动类型阅读

| 改动类型 | 先读 |
| --- | --- |
| 公共用法或介绍 | `README.md`、`README.zh-CN.md`、`docs/usage.md` |
| CLI 与配置契约 | v1：`docs/reference.md`；v2：`docs/specs/spec-2026-12-27-config-schema.md` |
| 架构、模块边界与本地开发 | `docs/tech/index.md`（总览 `docs/tech/architecture.md`，规范 `docs/tech/development.md`） |
| 进度、路线图与讨论归档 | `TODO.md`、`docs/roadmap.md`、`docs/discussions/`、`docs/archive/` |
| 版本变更与发版准备 | `CHANGELOG.md`、`CHANGELOG.zh-CN.md`、`scripts/sync-version.py` |

## 项目边界

- **语言与双语同步**：代码标识符、CLI、日志、异常与配置键用英文；AI 新增/编辑 Python 注释和 docstring 用中文（仅约束 AI）；内部文档默认中文，根目录双语 `README.md` / `README.zh-CN.md` 与 `CHANGELOG.md` / `CHANGELOG.zh-CN.md` 同步维护。
- **README 严格保护**：
  - 公开改动与 README 冲突时，仅同步修正双语 README（`README.md`、`README.zh-CN.md`）中受影响的已有内容；无冲突不顺带修改。未经明确授权不新增内容，删除现有内容须先征得同意。
  - 有值得补充或调整的内容时，主动沿用原章节、格式与语气提出修改草案（说明位置与理由）并询问是否同步双语 README；确认前不写入。
- **Git 分支与发版纪律**：
  - `dev` 为日常开发分支，大改动或并行实验按需从 `dev` 切特性分支（`feat/*`、`fix/*`、`refactor/*`）或 `git worktree` 完成后合回 `dev`；`main` 仅保留正式发布态，若当前位于 `main`/`master`，修改前先提醒并切回开发分支，未经明确授权不直接编辑。
  - 开发期在 `dev`（或特性分支）产生公开或实质改动时，及时同步追加到 `CHANGELOG.md` 与 `CHANGELOG.zh-CN.md` 的 `## [Unreleased]` 下，不提前写入正式版本号与发布日期。
  - 唯一版本源为 `Cargo.toml` 的 `[workspace.package].version`（`pyproject.toml` 冻结于 `v0.1.0-python-prototype` 基线，不参与同步）；变更版本使用 `python scripts/sync-version.py --set <X.Y.Z>`（不手改 `app/pubspec.yaml` 版本号）并刷新 `Cargo.lock`，校验一致性运行 `python scripts/sync-version.py --check`。
  - 准备发版、升版本号或合入 `main` 前，主动提醒用户显式调用 `git-release-standard` 执行发版预检与清单；`git merge`、`git rebase`、`git tag`、`git push`、创建远端 Release 与删除分支须先列出完整命令与影响范围，获用户明确授权后再执行。
- **基线与架构**：改冻结 Python CLI 时保持子命令、退出码、输出与 `--dry-run` 语义稳定，渲染逻辑留在 `src/spud_imprint/pipeline.py` 及下游不塞进 CLI；不手改 `app/lib/src/rust/` 生成绑定（改 `crates/colophon-ffi/src/api/` 后在 `app/` 跑 `flutter_rust_bridge_codegen generate`）；改架构或文档入口时同步更新 `docs/tech/architecture.md` 与本文件。
- **资产与脚本**：不建 `v0.5.py` 等带版本号脚本（改用 Git commit/tag）；保留 `legacy/`；不提交真实照片、`local/`、生成输出、缓存、构建产物或虚拟环境（小型脱敏测试素材改放 `tests/fixtures/`）。
- **验证与提交**：
  - 按改动范围执行验证：Python 跑 `python -m unittest discover -s tests`；Rust 跑 `cargo test --workspace` 与 `cargo clippy --workspace --all-targets`；Flutter 跑 `flutter analyze`、`flutter test`（Windows 构建用 `flutter build windows --debug`）；版本清单跑 `python scripts/sync-version.py --check`；文档改动跑 `project-docs` 的 `audit_docs.py`。
  - 涉及渲染效果、排版或 Flutter 界面布局的改动，交付前先渲染/截图并通过图像检查确认视觉对齐、留白与对比度无明显瑕疵（临时截图与脚本放 scratch 目录，不入库）。
  - 完成改动后默认仅暂存本轮相关文件自动提交（要求暂不提交或先人工检查除外），用 Conventional Commits 且每个 body bullet 单独传 `-m`，提交后跑 `git log -1 --format=full` 核验。
