# 路线图

## 已完成里程碑

- [阶段 2：Flutter 桌面工作台（Windows 优先）][completed-phase2]
- [阶段 1：Rust 核心库与原生 CLI][completed-phase1]
- [阶段 0：冻结旧原型与定义契约][completed-phase0]
- [Python CLI 与 Tauri 原型（v0.1.0-python-prototype）][completed-v010]

## 当前里程碑

<a id="阶段-3多端扩展与发布流程"></a>

- [阶段 3：多端扩展与发布流程][current]

## 后续里程碑

### 外部环境依赖的移动真机发布、签名与 HarmonyOS NEXT

预期结果：在具备相应系统环境与开发者证书后，完成 Android / iOS 真机相册适配与打包、Windows / macOS / iOS 代码签名与公证，以及 HarmonyOS NEXT `.hap` 构建分发。
依赖：阶段 3 中的桌面多端宿主、响应式布局、媒体存储抽象与 CI/Release 流水线稳定可用；并需额外准备 Android SDK/NDK、Apple 开发者账号与证书、Windows 代码签名证书，以及 OpenHarmony Flutter 工具链与 DevEco Studio（若适配链阻塞则回退评估 ArkTS + `ohos-rs` 套壳）。

- [ ] 完成 Android / iOS 真机相册读写适配与安装包测试
- [ ] 接入 Windows / macOS / iOS 正式代码签名与公证秘密变量
- [ ] 验证 HarmonyOS NEXT 工具链或 ArkTS + `ohos-rs` 退路构建
- [ ] 核对并同步本里程碑影响的项目文档

## Backlog

### 准备 GitHub 页面效果展示图

价值：为开源仓库与 README 提供真实、干净的效果对比素材。
初步思路：从 `local/real-tests/input/` 中挑选隐私风险低的样张（花卉、公共景点远景或城市天际线），避开人群和车辆密集街景；使用已落地的 Rust 渲染引擎与内置预设生成中等尺寸展示图，剥离 GPS、序列号、作者、版权等敏感 EXIF，存放于展示目录并在文档中注明作者授权。
待决问题：确定最终展示样张清单、存放目录及 README 引用方式。

### 相机品牌 SVG Logo 资产收集与授权核查

价值：支撑 `source = "auto_exif_make"` 的矢量无损品牌 Logo 渲染。
初步思路：优先收集常见相机品牌单色 SVG，核实商标与开源分发边界，并支持用户导入自定义 SVG。
待决问题：内置分发清单范围及版权声明方式。

### 默认字体轻量分发策略

价值：控制全端安装包与仓库体积，避免捆绑过大的可变字体文件。
初步思路：评估优先调用系统字体、随包附带轻量字体或按需下载字体包的方案（替代当前仓库内的 `assets/fonts/NotoSerifSC-VF.ttf`）。
待决问题：跨平台默认衬线/无衬线中文字体回退体验是否一致。

[completed-phase2]: archive/milestone-2026-12-27-phase-2-flutter-desktop-workbench.md
[completed-phase1]: archive/milestone-2026-12-27-phase-1-rust-core-and-cli.md
[completed-phase0]: archive/milestone-2026-12-27-phase-0-freeze-and-schema.md
[completed-v010]: archive/milestone-2026-12-27-python-cli-and-tauri-prototype.md
[current]: ../TODO.md
