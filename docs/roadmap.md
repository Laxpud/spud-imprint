# 路线图

## 已完成里程碑

- [Python CLI 与 Tauri 原型（v0.1.0-python-prototype）][completed-v010]

## 当前里程碑

- [阶段 0：冻结旧原型与定义契约][current]

## 后续里程碑

### 阶段 1：Rust 核心库与原生 CLI

目标：在无 GUI 状态下按 [v2 Schema 规格][schema-v2] 跑通 `colophon-core` 与 `colophon-cli`，验证画质、色彩、打印物理尺寸与专业相框排版。
完成条件：使用命令行与真实样张完成打印、流媒体分享和视频三类导出，以及 2–3 套专业相框模板验证，并具备自动化单元测试。

- [ ] 初始化 Cargo Workspace（`colophon-core` 与 `colophon-cli`）及纯 Rust 依赖选型验证
- [ ] 实现 v2 Schema（TOML / JSON）解析、合并优先级与严格未知键校验
- [ ] 按 **打印 → 流媒体分享 → 视频** 优先级实现几何求解器、有效 DPI 检查、ICC 转换与 EXIF 策略
- [ ] 实现不对称底栏、多元素槽位（EXIF 模板、自定义标题、SVG 品牌 Logo、分割线）与真 alpha 投影渲染
- [ ] 提供 2–3 套专业内置模板与输出规格预设，完成真实样张与单元测试验证
- [ ] 核对并同步本里程碑影响的项目文档

### 阶段 2：Flutter 桌面工作台（Windows 优先）

目标：让 `colophon-core` 与 Flutter 界面联调，形成日常可用的桌面工作台（替代原 React + Konva.js 交互预览计划）。
完成条件：在 Windows 桌面端完成选图、切换样式与输出规格、同内核缩略图实时预览、输出尺寸/有效 DPI 提示、文案与 Logo 编辑，以及带进度与取消的批量导出。

- [ ] 搭建 Flutter 工程并通过 `flutter_rust_bridge` 接入 `colophon-core`
- [ ] 实现预览缩略图渲染与输出规格参数（像素尺寸 / 有效 DPI / 告警）实时展示
- [ ] 实现样式模板切换、底栏文案/Logo 编辑与拖拽微调写回 v2 配置
- [ ] 实现并发批量导出、实时逐张进度与取消控制
- [ ] 核对并同步本里程碑影响的项目文档

### 阶段 3：多端扩展与发布流程

预期结果：将已稳定的工作台与 CLI 扩展至 macOS / Linux 桌面、iOS / Android 移动端与 HarmonyOS NEXT，并建立版本号策略、changelog、GitHub Release、CI 自动构建与安装包签名发布流程。
依赖：阶段 2 在 Windows 桌面端稳定可用；HarmonyOS 适配需提前准备 OpenHarmony Flutter 工具链与 DevEco Studio（若适配链阻塞则回退评估 ArkTS + `ohos-rs` 套壳）。

- [ ] 核对并同步本里程碑影响的项目文档

## Backlog

### 准备 GitHub 页面效果展示图

价值：为开源仓库与 README 提供真实、干净的效果对比素材。
初步思路：从 `local/real-tests/input/` 中挑选隐私风险低的样张（花卉、公共景点远景或城市天际线），避开人群和车辆密集街景；生成中等尺寸展示图，剥离 GPS、序列号、作者、版权等敏感 EXIF，存放于展示目录并在文档中注明作者授权。
待决问题：是否等阶段 1 新渲染引擎产出专业相框后一次性生成展示图。

### 相机品牌 SVG Logo 资产收集与授权核查

价值：支撑 `source = "auto_exif_make"` 的矢量无损品牌 Logo 渲染。
初步思路：优先收集常见相机品牌单色 SVG，核实商标与开源分发边界，并支持用户导入自定义 SVG。
待决问题：内置分发清单范围及版权声明方式。

### 默认字体轻量分发策略

价值：控制全端安装包与仓库体积，避免捆绑过大的可变字体文件。
初步思路：评估优先调用系统字体、随包附带轻量字体或按需下载字体包的方案（替代当前仓库内的 `assets/fonts/NotoSerifSC-VF.ttf`）。
待决问题：跨平台默认衬线/无衬线中文字体回退体验是否一致。

[completed-v010]: archive/milestone-2026-12-27-python-cli-and-tauri-prototype.md
[current]: ../TODO.md
[schema-v2]: specs/spec-2026-12-27-config-schema.md
