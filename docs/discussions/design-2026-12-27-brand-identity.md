# 品牌与命名设计讨论

- **状态**：草案（已完成方向共识，尚未转为正式 spec / 实施计划）
- **日期**：2026-12-27
- **关联文档**：[需求重塑、技术栈重构与分段推进讨论](requirement-2026-12-27-redesign-and-phases.md) · [当前任务入口](../../TODO.md)

> **边界说明**：本文档记录品牌与命名方向讨论结果，**保存草案不等于授权实施**。仓库名称、`pyproject.toml` 包名、CLI 命令与文档标题目前仍保持 `Spud Imprint` / `spud-imprint`，待后续进入重构或发布准备阶段再统一调整。

## 一、更名动因与现状回顾

- **原名 `Spud Imprint` 的优点**：`Imprint` 具备“压印、落款、出版印记”的印刷质感，契合以打印装裱为首的核心定位；`Spud` 具有个人辨识度，不容易撞名。
- **原名的不足**：`Spud` 偏日常玩梗，与后续“专业相框、品牌 Logo、高精度打印、色彩管理”的产品气质略有割裂；整体字符较长，在移动端桌面图标下容易截断，作为 CLI 命令输入也偏繁琐。
- **融入个人 ID `laxpud`**：`laxpud` 来自 `lax + spud`（迟钝番薯）。新产品名选择 **`Colophon`**（出版界指书籍或画册末尾记录纸张、字体与印制信息的“尾记/落款”），既贴合摄影作品加框与标注 EXIF 参数的语义，又能与“不急不躁、慢工出细活”的 `lax` 气质自然呼应。

## 二、已达成共识（命名层级与融合策略）

不将 `laxpud` 与 `Colophon` 硬拼成单个词，而是采用**“厂牌 + 产品名”双层结构**（类似 Adobe Lightroom）：对外正式场合统一使用 `Laxpud Colophon`，日常界面、图标与正文语境简称 `Colophon`。

| 使用场景 | 约定名称 | 说明 |
| --- | --- | --- |
| 完整正式名 | `Laxpud Colophon` | 用于 GitHub 仓库标题、README、发布页、官网及宣传文案，便于未来扩展其他 Laxpud 工具 |
| 产品短名 | `Colophon` | 8 个字母，用于 App 图标、界面内与正文简称，桌面与移动端图标下方不易截断 |
| CLI 命令名 | `colophon` | 简短易输入 |
| 多端包名（方向） | `com.laxpud.colophon` | 反向域名形式，确保多端唯一；顶级域前缀待最终确认 |

> `by Laxpud` 仅用于关于页、页脚等制作者署名语境，不作为独立的产品名称层级。

## 三、品牌表达与视觉提案（设计提案）

> 本节为延伸创意提案，尚未最终拍板，后续可按需取舍或调整。

- **品牌哲学与 Slogan 候选**：将 `lax` 诠释为从容、慢工打磨照片的精神，候选标语：
  - 英文：`Slow craft for finished photographs.`
  - 英文：`Unhurried framing & imprint, by Laxpud.`
  - 中文：`慢工落款，给好照片最后的仪式感。`
- **中文名称候选**：
  - 方案 A：中文短名 `尾记`，副标 `迟钝番薯出品`；
  - 方案 B：全端统一展示英文 `Colophon`，副标配 `迟钝番薯出品`。
- **视觉与小细节提案**：
  - App Icon 采用极简留白画框，并在右下角点缀一枚暖陶土色 / 番薯红（terracotta）的落款印章点；
  - 关于页或启动页底部标注 `Crafted slowly by Laxpud (迟钝番薯)`；
  - 内置一套以作者命名的示例落款预设（如 `Laxpud Signature`）。
- **Rust 工程标识映射提案**：未来的 Cargo Workspace 优先使用 `colophon-core` 与 `colophon-cli`；若公开发布到 crates.io 时遇重名，再回退为 `laxpud-colophon` 等带厂牌前缀的包名。

## 四、待决问题

1. **是否启用中文短名**：采用中文名“尾记”，还是全端统一使用 `Colophon`。
2. **包名顶级域前缀**：最终使用 `com.laxpud.colophon`、`dev.laxpud.colophon` 还是 `io.laxpud.colophon`。
3. **外部标识重名核查与更名时机**：何时对 GitHub 仓库路径（是否从 `spud-imprint` 改为 `colophon` 或 `laxpud-colophon`）、crates.io 及各应用商店名称进行核查并执行更名。
4. **视觉资产定稿**：App Icon、配色规范与字体搭配的正式设计。
