# 技术文档

核对基线：`v0.1.0-python-prototype`（提交 `e4fe2c7`）。当前任务见 [TODO.md][todo]，后续里程碑与 Backlog 见 [roadmap.md][roadmap]。

先读[架构说明][architecture]，再按需要查阅开发者实操或已冻结的基线资料：

- [架构说明][architecture]：C4 系统上下文、冻结原型容器/组件与源码映射，以及 Laxpud Colophon（Rust + Flutter）目标架构。
- [本地开发与协作规范][development]：Python 原型与 Rust/Flutter 工具链前提、测试分层、素材规范与 Git 约定。
- [代码导览教程][walkthrough]：面向初学者的 `v0.1.0-python-prototype` Python 执行流程导读。
- [Windows CLI 打包验证][packaging]：`v0.1.0-python-prototype` 的 PyInstaller one-dir 构建与冒烟测试记录。
- [Tauri GUI 技术原型][gui-proto]：已冻结的 `v0.1.0-python-prototype` Tauri 2 桌面壳说明。

关联契约与用户文档：[v2 配置与输出规格契约][spec-v2] · [v1 CLI 与配置参考][ref] · [使用说明][usage]

[todo]: ../../TODO.md
[roadmap]: ../roadmap.md
[architecture]: architecture.md
[development]: development.md
[walkthrough]: code-walkthrough.md
[packaging]: packaging.md
[gui-proto]: gui-prototype.md
[spec-v2]: ../specs/spec-2026-12-27-config-schema.md
[ref]: ../reference.md
[usage]: ../usage.md
