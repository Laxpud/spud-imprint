# 历史归档：阶段 2：Flutter 桌面工作台（Windows 优先）

- **归档日期**：2026-12-27
- **完成提交**：`bdd255f`

---

### 当前里程碑：阶段 2：Flutter 桌面工作台（Windows 优先）

目标：让 `colophon-core` 与 Flutter 界面联调，形成日常可用的桌面工作台（替代原 React + Konva.js 交互预览计划）。
完成条件：在 Windows 桌面端完成选图、切换样式与输出规格、同内核缩略图实时预览、输出尺寸/有效 DPI 提示、文案与 Logo 编辑，以及带进度与取消的批量导出。
关联文档：[v2 Schema 规格][schema-v2] · [架构说明][arch] · [技术文档][tech]

- [x] 在本机安装并验证 Flutter SDK 开发环境（阶段 0 顺延）
  - 验证：`flutter doctor -v` 已确认 Flutter 3.50.4（Dart 3.14.4）与 Visual Studio 2026 Windows 桌面工具链就绪（Android SDK 留待阶段 3）。
- [x] 搭建 Flutter 工程并通过 `flutter_rust_bridge` 接入 `colophon-core`
  - 验证：已落地 `crates/colophon-ffi` 与 `app/`，`cargo test --workspace`（26 项）、`flutter analyze`、`flutter test`（含真实 DLL FFI 冒烟测试）及 `flutter build windows --debug` 均通过。
- [x] 实现预览缩略图渲染与输出规格参数（像素尺寸 / 有效 DPI / 告警）实时展示
  - 验证：`colophon-core` 新增 `render_preview`，`app/lib/src/widgets/preview_canvas.dart` 与 `app/test/ffi_smoke_test.dart` 已验证真实 PNG 预览、EXIF 与低 DPI 告警展示。
- [x] 实现样式模板切换、底栏文案/Logo 编辑与拖拽微调写回 v2 配置
  - 验证：`StyleEditorState` 单元测试与工作台 Widget 测试已覆盖预设切换、元素增删编辑、拖拽偏移写回及 v2 TOML/JSON 读写往返。
- [x] 实现并发批量导出、实时逐张进度与取消控制
  - 验证：`run_batch_cancellable` 单测、Widget 取消测试及 `ffi_smoke_test.dart` 流式真实导出测试均通过。
- [x] 核对并同步本里程碑影响的项目文档

### 下一个里程碑：阶段 3：多端扩展与发布流程

见[路线图][next]。

[schema-v2]: ../specs/spec-2026-12-27-config-schema.md
[arch]: ../tech/architecture.md
[tech]: ../tech/index.md
[next]: ../roadmap.md#阶段-3多端扩展与发布流程
