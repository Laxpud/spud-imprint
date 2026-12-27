# Laxpud Colophon 配置与输出规格 Schema 契约（v2）

- **状态**：已定稿（阶段 0 契约，待阶段 1 实现）
- **Schema 版本**：`schema_version = 2`
- **日期**：2026-12-27
- **关联文档**：[架构说明](../tech/architecture.md) · [路线图](../roadmap.md) · [需求重塑与分段推进讨论](../discussions/requirement-2026-12-27-redesign-and-phases.md) · [品牌与命名设计讨论](../discussions/design-2026-12-27-brand-identity.md) · [当前任务](../../TODO.md)

> **边界说明**：本文档定义阶段 1 起 Rust 核心库与原生 CLI 的目标配置契约，**目前尚未在代码库中实现**。磁盘主格式为 **TOML**（便于手写与审阅），核心内部数据模型须同时支持 **JSON** 序列化供 Flutter 与跨端桥接使用。本版本为**全新干净 Schema（v2）**，不向下兼容 `v0.1.0-python-prototype` 的旧 `layout_mode` / `frame_mode` 字段。

## 一、顶层文件类型与合并优先级

所有配置文件都必须包含两个顶层必填字段：`schema_version = 2` 与 `kind`。按职责拆为三类文件：

| `kind` | 用途 | 顶层表 |
| --- | --- | --- |
| `"style"` | 视觉样式与印记模板（画框、背景、照片效果、文字/Logo/分割线） | `[meta]`、`[frame]`、`[background]`、`[photo]`、`[[elements]]` |
| `"profile"` | 输出规格预设（目标尺寸/DPI、色彩管理、元数据策略、导出格式） | `[meta]`、`[target]`、`[color]`、`[metadata]`、`[export]` |
| `"job"` | 单图或批处理作业配置（输入输出与要应用的样式/规格组合） | `[meta]`、`[io]`、`style`、`profiles`，以及可选内联覆盖表 |

### `[meta]`（可选，推荐用于 `style` / `profile`）

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `id` | `string` | 预设唯一标识（如 `"gallery-classic"`、`"print-4x6-300dpi"`） |
| `name` | `string` | 面向界面的显示名称 |
| `description` | `string` | 简短用途说明 |

### `[io]`（`kind = "job"` 必填）

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `input` | `string` | 是 | — | 输入文件或目录路径 |
| `output` | `string` | 是 | — | 输出文件（单图）或目录（批处理）路径 |
| `filename_template` | `string` | 否 | `"{stem}_{profile}"` | 批处理输出文件名模板，支持 `{stem}`、`{profile}`、`{ext}` 等变量 |
| `overwrite` | `bool` | 否 | `false` | 目标文件已存在时是否允许覆盖 |

### 引用与合并优先级

- `job.style` 可填预设名、文件路径，或直接写内联表。
- `job.profiles` 为非空数组，每项可填预设名、文件路径，或内联表；传入多个规格时，一次输入会按规格依次导出多份成品。
- 合并优先级从低到高：**内置默认值 < 命名预设（`style` / `profile`） < `job` 内联覆盖 < CLI 参数覆盖**。
- **严格校验**：遇到任何未知配置键必须报错并拒绝执行，不再静默忽略拼写错误。

## 二、基础值类型约定

为消除旧版 `*_mm` 与 `*_relative` 并存导致的优先级冲突，v2 对带单位的度量统一使用显式结构。

### 1. 长度值 `Length`

TOML 内联表与 JSON 对象同构：

```toml
{ unit = "ratio", value = 0.05 }
```

| `unit` | 含义与换算规则 | 适用模式 |
| --- | --- | --- |
| `"ratio"` | 相对于最终画布短边 `min(canvas_w, canvas_h)` 的比例（个别字段另有基准时在下方注明） | 所有模式 |
| `"px"` | 绝对像素值 | 所有模式 |
| `"mm"` | 物理毫米，按 `target.dpi` 换算为像素（`mm * dpi / 25.4`） | **仅 `print`** |
| `"pt"` | 排版磅值（`1 pt = 25.4 / 72 mm`），按 `target.dpi` 换算为像素 | **仅 `print`** |

> 在非 `print` 模式（`social`、`video`、`original`）下，若配置中出现 `unit = "mm"` 或 `unit = "pt"`，配置校验阶段必须直接报错并提示改用 `"ratio"` 或 `"px"`，避免引入隐式默认 DPI。

### 2. 颜色值 `Color`

统一使用十六进制字符串 `#RRGGBB` 或 `#RRGGBBAA`（大小写不敏感），跨 TOML、JSON 与 Flutter 保持一致。对于不支持透明度的输出层（如纯色背景），配置了 alpha 时应按校验规则拒绝或明确合成底色。

### 3. 比例值 `Aspect`

- `"photo"`：跟随原图经方向校正后的宽高比。
- `"W:H"` 字符串（如 `"16:9"`、`"3:4"`、`"4:5"`、`"1:1"`）：要求 `W > 0` 且 `H > 0`。

## 三、输出规格契约（`kind = "profile"`）

### 1. `[target]`（按使用优先级排序）

#### `mode = "print"`（优先级 1）

目标画布由物理尺寸与目标 DPI 共同确定：

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `dpi` | `number` | 否 | `300` | 目标打印 DPI，必须 `> 0` |
| `width_mm` / `height_mm` | `number` | 条件必填 | — | 固定相纸尺寸模式（必须同时提供，且均 `> 0`） |
| `auto_orient` | `bool` | 否 | `true` | 固定相纸模式下，按原图横竖自动旋转相纸长短边 |
| `aspect` | `Aspect` | 条件必填 | — | 按比例模式（例如 `"photo"`），与 `long_edge_mm` 或 `short_edge_mm` 二选一搭配 |
| `long_edge_mm` / `short_edge_mm` | `number` | 条件必填 | — | 与 `aspect` 搭配指定单边物理长度，不可与 `width_mm` / `height_mm` 混用 |
| `min_effective_dpi` | `number` | 否 | `240` | 主体照片有效 DPI 告警阈值；低于该值时输出非阻断告警并报告实际有效 DPI |
| `allow_upscale` | `bool` | 否 | `false` | `false` 时低像素原图不放大，保持实际像素居中并触发有效 DPI 告警；`true` 时高质量插值到内框并同样触发告警 |

#### `mode = "social"`（优先级 2）

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `aspect` | `Aspect` | 否 | `"photo"` | 输出画幅比例，常用 `"photo"`、`"3:4"`、`"4:5"`、`"1:1"` |
| `max_long_edge_px` | `integer` | 是 | — | 画布长边像素上限（正整数）；仅做下采样，不放大 |
| `max_file_size_kb` | `integer` | 否 | — | 可选文件体积上限（KB）；设置后对 JPEG / WEBP 执行质量搜索以逼近上限 |
| `min_quality` | `integer` | 否 | `70` | 体积搜索时的最低质量下限（`1..=100`）；降至此值仍超限时发出告警并按此质量导出 |

#### `mode = "video"`（优先级 3）

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `width_px` | `integer` | 是 | — | 精确输出画布宽度（正整数，如 `3840`、`1920`、`2160`） |
| `height_px` | `integer` | 是 | — | 精确输出画布高度（正整数，如 `2160`、`1080`、`3840`） |
| `allow_upscale` | `bool` | 否 | `false` | `false` 时低像素原图不放大居中；`true` 时等比插值适配安全区 |

#### `mode = "original"`（可选无损母版）

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `aspect` | `Aspect` | 否 | `"photo"` | 保持原图 1:1 不缩放，向外扩展画布至目标比例并加上相框边距 |

### 2. `[color]`

| 字段 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `icc_policy` | `"srgb" \| "preserve" \| "custom"` | `social`/`video` 为 `"srgb"`；`print`/`original` 为 `"preserve"` | 色彩空间处理策略 |
| `icc_profile_path` | `string` | — | 当 `icc_policy = "custom"` 时必填，指向目标 ICC 文件路径 |

### 3. `[metadata]`

| 字段 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `auto_orient` | `bool` | `true` | 渲染前先按 EXIF Orientation 校正像素方向 |
| `exif_policy` | `"strip_sensitive" \| "strip_all" \| "preserve_all"` | `social` 为 `"strip_sensitive"`；`video` 为 `"strip_all"`；`print`/`original` 为 `"preserve_all"` | `"strip_sensitive"` 移除 GPS、机身/镜头序列号等隐私标签 |

### 4. `[export]`

| 字段 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `format` | `"jpeg" \| "png" \| "webp" \| "tiff"` | `"jpeg"` | 输出文件格式 |
| `quality` | `integer` | `95` | 导出质量（`1..=100`，作用于 JPEG / WEBP） |
| `write_dpi` | `bool` | `print` 为 `true`，其余为 `false` | 为 `true` 时将 `target.dpi` 写入输出文件 DPI 元数据 |

## 四、视觉样式契约（`kind = "style"`）

### 1. `[frame]`

| 字段 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `padding.top` / `right` / `bottom` / `left` | `Length` | 四边均为 `{ unit = "ratio", value = 0.05 }` | 四边独立边距，支持不对称画廊/拍立得下宽底栏 |
| `photo_fit` | `"contain" \| "cover"` | `"contain"` | 照片放入内框的方式；`"contain"` 完整显示不裁切（`"cover"` 预留） |

### 2. `[background]`

按 `kind` 区分：

- `kind = "solid"`：
  - `color`：`Color`（必填，不支持透明通道）
- `kind = "blurred_photo"`：
  - `blur_radius`：`Length`（模糊半径）
  - `extra_scale`：`number`（默认 `1.5`，必须 `>= 1.0`，防止模糊边缘露底）
  - `fit_mode`：`"cover" | "contain"`（默认 `"cover"`）
  - `opacity`：`number`（默认 `1.0`，范围 `0.0..=1.0`）
  - `fallback_color`：`Color`（默认 `"#12161E"`，半透明时作为底层底色）

### 3. `[photo]`

| 字段 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `corner_radius` | `Length` | `{ unit = "px", value = 0 }` | 照片圆角半径 |
| `shadow.enabled` | `bool` | `false` | 是否绘制照片投影 |
| `shadow.offset_x` / `offset_y` | `Length` | `0` | 投影水平/垂直偏移 |
| `shadow.blur_radius` | `Length` | `0` | 投影模糊半径 |
| `shadow.color` | `Color` | `"#00000040"` | 投影颜色（支持 `#RRGGBBAA` 真实 alpha 混合） |

### 4. `[[elements]]`（可组合印记元素）

公共字段：

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `id` | `string` | 否 | — | 元素唯一标识，供 UI 编辑与 `job` 覆盖引用 |
| `kind` | `"text" \| "logo" \| "divider"` | 是 | — | 元素类型 |
| `zone` | `"bottom_bar" \| "top_bar" \| "left_bar" \| "right_bar" \| "canvas" \| "photo"` | 是 | — | 所在布局区域（`photo` 相对于照片主体区域） |
| `anchor` | 9 宫格枚举 | 是 | — | `top_left`、`top_center`、`top_right`、`center_left`、`center`、`center_right`、`bottom_left`、`bottom_center`、`bottom_right` |
| `offset.x` / `offset.y` | `Length` | 否 | `0` | 相对锚点的偏移量；同时承载未来界面拖拽后的自由坐标 |

#### `kind = "text"`

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `template` | `string` | 是 | — | 文本模板；支持 EXIF 占位符（如 `{make}`、`{model}`、`{lens}`、`{focal_length}`、`{focal_length_35mm}`、`{aperture}`、`{shutter_speed}`、`{iso}`、`{date}`、`{datetime}`）及 `{custom.<key>}`，也可填写纯静态文案 |
| `missing_field_policy` | `"omit" \| "placeholder"` | 否 | `"omit"` | `"omit"` 自动省略缺失字段及其相邻多余空格/分隔符；`"placeholder"` 使用 `placeholder` 字符串替代 |
| `placeholder` | `string` | 否 | `""` | 当 `missing_field_policy = "placeholder"` 时生效 |
| `font_family` | `string` | 是 | — | 字体族名或字体文件路径 |
| `font_weight` | `integer` | 否 | `400` | 字重（`100..=900`） |
| `font_size` | `Length` | 是 | — | 字号 |
| `color` | `Color` | 是 | — | 主文字颜色（支持 `#RRGGBB` / `#RRGGBBAA`） |
| `align` | `"left" \| "center" \| "right"` | 否 | `"left"` | 多行文本内部对齐方式 |
| `line_height` | `number` | 否 | `1.3` | 行高倍数（必须 `> 0`） |
| `letter_spacing` | `Length` | 否 | `0` | 字距微调 |
| `shadow` | 内联表 | 否 | — | 可选文字阴影：`offset_x`、`offset_y`、`blur_radius`、`color` |

#### `kind = "logo"`

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `source` | `string` | 是 | — | `"auto_exif_make"`（按 EXIF `Make` 自动匹配内置 SVG Logo）或显式 SVG 名称/路径 |
| `height` | `Length` | 是 | — | 目标渲染高度，宽度按 SVG 原始比例等比推导 |
| `tint` | `Color` | 否 | — | 可选单色着色（适合在深浅底栏切换 Logo 颜色） |
| `fallback` | `"omit" \| "error"` | 否 | `"omit"` | 未找到匹配 SVG 时的处理方式 |

#### `kind = "divider"`

| 字段 | 类型 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- | --- |
| `orientation` | `"vertical" \| "horizontal"` | 是 | — | 分割线方向 |
| `length` | `Length` | 是 | — | 分割线长度 |
| `thickness` | `Length` | 是 | — | 分割线粗细 |
| `color` | `Color` | 是 | — | 分割线颜色（支持 `#RRGGBBAA`） |

## 五、校验错误与非阻断告警契约

- **配置校验错误（阻断）**：在开始处理任何图片前完成全量校验，聚合返回全部字段路径与原因（例如未知键、单位与模式冲突、颜色格式错误、比例非法、物理尺寸互斥参数同时存在等）。CLI 返回非 0 退出码且不写入输出文件。
- **单图处理告警（非阻断）**：不中断整批任务，在 CLI 输出与未来 GUI 结果列表中逐张返回结构化告警码和说明。典型告警包括：
  - `effective_dpi_below_threshold`：打印模式下主体照片有效 DPI 低于 `min_effective_dpi`（附带实际有效 DPI）；
  - `missing_exif_fields`：模板中部分 EXIF 字段缺失；
  - `file_size_limit_exceeded`：流媒体模式质量已降至 `min_quality` 仍超过 `max_file_size_kb`；
  - `logo_not_found`：`fallback = "omit"` 时跳过缺失的品牌 Logo。

## 六、TOML 示例

### 1. 打印输出规格（6 寸 300 DPI）

```toml
schema_version = 2
kind = "profile"

[meta]
id = "print-4x6-300dpi"
name = "6寸相纸 300 DPI"

[target]
mode = "print"
width_mm = 152.4
height_mm = 101.6
auto_orient = true
dpi = 300
min_effective_dpi = 240
allow_upscale = false

[color]
icc_policy = "preserve"

[metadata]
auto_orient = true
exif_policy = "preserve_all"

[export]
format = "jpeg"
quality = 98
write_dpi = true
```

### 2. 专业下宽底栏样式

```toml
schema_version = 2
kind = "style"

[meta]
id = "gallery-bottom-bar"
name = "画廊白底栏"

[frame]
photo_fit = "contain"

[frame.padding]
top = { unit = "ratio", value = 0.04 }
right = { unit = "ratio", value = 0.04 }
left = { unit = "ratio", value = 0.04 }
bottom = { unit = "ratio", value = 0.14 }

[background]
kind = "solid"
color = "#FFFFFF"

[photo]
corner_radius = { unit = "px", value = 0 }

[photo.shadow]
enabled = false

[[elements]]
id = "camera_info"
kind = "text"
zone = "bottom_bar"
anchor = "center_left"
offset = { x = { unit = "ratio", value = 0.04 }, y = { unit = "px", value = 0 } }
template = "{make} {model}\n{lens}"
missing_field_policy = "omit"
font_family = "sans-serif"
font_weight = 600
font_size = { unit = "ratio", value = 0.022 }
color = "#1F2329"
align = "left"
line_height = 1.35

[[elements]]
id = "brand_logo"
kind = "logo"
zone = "bottom_bar"
anchor = "center_right"
offset = { x = { unit = "ratio", value = -0.26 }, y = { unit = "px", value = 0 } }
source = "auto_exif_make"
height = { unit = "ratio", value = 0.032 }
fallback = "omit"

[[elements]]
id = "bar_divider"
kind = "divider"
zone = "bottom_bar"
anchor = "center_right"
offset = { x = { unit = "ratio", value = -0.24 }, y = { unit = "px", value = 0 } }
orientation = "vertical"
length = { unit = "ratio", value = 0.055 }
thickness = { unit = "ratio", value = 0.0015 }
color = "#D0D7DE"

[[elements]]
id = "exposure_info"
kind = "text"
zone = "bottom_bar"
anchor = "center_right"
offset = { x = { unit = "ratio", value = -0.04 }, y = { unit = "px", value = 0 } }
template = "{focal_length_35mm}  {aperture}  {shutter_speed}  ISO {iso}\n{date}"
missing_field_policy = "omit"
font_family = "sans-serif"
font_weight = 400
font_size = { unit = "ratio", value = 0.018 }
color = "#57606A"
align = "right"
line_height = 1.4
```

### 3. 批处理作业配置

```toml
schema_version = 2
kind = "job"
style = "gallery-bottom-bar"
profiles = ["print-4x6-300dpi", "social-2048-srgb"]

[io]
input = "./local/real-tests/input"
output = "./local/real-tests/output"
filename_template = "{stem}_{profile}"
overwrite = false
```
