# 当前工作

### 当前里程碑：阶段 1：Rust 核心库与原生 CLI

目标：在无 GUI 状态下按 [v2 Schema 规格][schema-v2] 跑通 `colophon-core` 与 `colophon-cli`，验证画质、色彩、打印物理尺寸与专业相框排版。
完成条件：使用命令行与真实样张完成打印、流媒体分享和视频三类导出，以及 2–3 套专业相框模板验证，并具备自动化单元测试。
关联文档：[v2 Schema 规格][schema-v2] · [架构说明][arch] · [技术文档][tech]

- [x] 初始化 Cargo Workspace（`colophon-core` 与 `colophon-cli`）及纯 Rust 依赖选型验证
- [x] 实现 v2 Schema（TOML / JSON）解析、合并优先级与严格未知键校验
- [ ] 按 **打印 → 流媒体分享 → 视频** 优先级实现几何求解器、有效 DPI 检查、ICC 转换与 EXIF 策略
  - 当前状态：已完成 Print / Social / Video / Original 几何求解、有效 DPI 告警与内置预设（`colophon inspect-layout` 可直接验证），待接入真实图像缩放、ICC 与 EXIF 编解码。
- [ ] 实现不对称底栏、多元素槽位（EXIF 模板、自定义标题、SVG 品牌 Logo、分割线）与真 alpha 投影渲染
- [ ] 提供 2–3 套专业内置模板与输出规格预设，完成真实样张与单元测试验证
- [ ] 核对并同步本里程碑影响的项目文档

### 下一个里程碑：阶段 2：Flutter 桌面工作台（Windows 优先）

见[路线图][next]。

[schema-v2]: docs/specs/spec-2026-12-27-config-schema.md
[arch]: docs/tech/architecture.md
[tech]: docs/tech/index.md
[next]: docs/roadmap.md#阶段-2flutter-桌面工作台windows-优先
