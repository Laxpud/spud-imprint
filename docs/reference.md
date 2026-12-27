# CLI 与配置参考（v1）

核对基线：`v0.1.0-python-prototype`（提交 `e4fe2c7`）。任务向步骤见[使用说明](usage.md)；下一阶段 Rust + Flutter 目标配置契约见 [v2 Schema 规格](specs/spec-2026-12-27-config-schema.md)。

## 一、CLI 命令与退出码

入口：`python -m spud_imprint` 或已安装脚本 `spud-imprint`。

### 全局参数

| 参数 | 说明 |
| --- | --- |
| `--version` | 输出版本号（`spud-imprint 0.1.0`）并退出 |

### `batch`

批量扫描输入目录并导出结果；未指定 `--input` / `--output` 时读取配置中的 `batch.input_dir` / `batch.output_dir`。

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `-i`, `--input <dir>` | 否 | 覆盖配置中的输入目录 |
| `-o`, `--output <dir>` | 否 | 覆盖配置中的输出目录 |
| `-c`, `--config <path>` | 否 | TOML 配置文件路径 |
| `-t`, `--template <name\|path>` | 否 | 内置模板名（不含 `.toml` 亦可）或模板文件路径 |
| `--dry-run` | 否 | 仅列出待处理文件与计划输出路径，不写入文件 |
| `--verbose` | 否 | 输出解析后的配置、模板与输入输出路径 |

### `preview`

复用同一套渲染流程处理单张图片并写入指定输出路径。

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `-i`, `--input <file>` | 是 | 输入图片文件路径 |
| `-o`, `--output <file>` | 是 | 输出图片文件路径（后缀会被修正为与导出格式一致） |
| `-c`, `--config <path>` | 否 | TOML 配置文件路径 |
| `-t`, `--template <name\|path>` | 否 | 内置模板名或模板文件路径 |
| `--verbose` | 否 | 输出解析后的配置、模板与输入输出路径 |

### `validate-config`

仅检查配置文件合法性与字体等文件路径，不处理图片。

| 参数 | 必填 | 说明 |
| --- | --- | --- |
| `-c`, `--config <path>` | 否 | TOML 配置文件路径 |
| `-t`, `--template <name\|path>` | 否 | 内置模板名或模板文件路径 |
| `-i`, `--input <dir>` | 否 | 显式传入时同步校验输入目录是否存在 |
| `--verbose` | 否 | 输出解析后的配置、模板与可选输入路径 |

合法时输出 `Config OK`。

### 退出码

| 退出码 | 含义 |
| --- | --- |
| `0` | 成功（含输入目录为空、`--dry-run`、无子命令打印帮助） |
| `1` | `batch` 存在单图处理失败，或 `preview` 渲染/导出失败 |
| `2` | 配置文件加载失败或校验失败（`ConfigValidationError`） |

### 支持的图片格式

- **输入扩展名**：`.jpg`、`.jpeg`、`.png`、`.bmp`、`.tiff`、`.tif`
- **输出格式与对应后缀**：`JPEG`（`.jpeg`）、`JPG`（`.jpg`）、`PNG`（`.png`）、`WEBP`（`.webp`）

## 二、v1 TOML 配置文件格式

示例文件位于 `examples/config.example.toml`；内置模板位于 `templates/`（`classic.toml`、`minimal.toml`、`poster-16x9.toml`）。加载覆盖顺序：**内置默认值 → 模板（`--template`）→ 配置文件（`--config`）→ CLI 路径参数**。

> 注意：以下默认值为 `src/spud_imprint/config.py` 中的代码默认值；`examples/config.example.toml` 另行显式设置了 `frame_mode = "fixed_aspect"` 与 `aspect_ratio = "16:9"`。

### `[batch]`

| 键 | 类型 | 默认值 | 取值与说明 |
| --- | --- | --- | --- |
| `input_dir` | `string` | `"input"` | 默认输入目录 |
| `output_dir` | `string` | `"output"` | 默认输出目录 |
| `filename_suffix` | `string` | `"_uniform_watermark"` | 追加在原文件名主干后的后缀 |
| `format` | `string` | `"JPEG"` | `JPEG`、`JPG`、`PNG`、`WEBP` |
| `quality` | `integer` | `100` | `1..100`（作用于 JPEG / WEBP） |

### `[canvas]`

| 键 | 类型 | 默认值 | 取值与说明 |
| --- | --- | --- | --- |
| `frame_mode` | `string \| null` | `None` | 推荐：`photo_aspect`（随照片比例）或 `fixed_aspect`（固定 `aspect_ratio`） |
| `layout_mode` | `string` | `"fit"` | 旧版布局（未设 `frame_mode` 时生效）：`original`、`fit`、`fill`、`stretch` |
| `aspect_ratio` | `string \| number \| null` | `16 / 9` | 支持 `"16:9"`、`"16/9"` 或正数；`"none"`/`"auto"` 表示跟随原图 |
| `background_color` | `[int, int, int]` | `[240, 240, 240]` | 画布背景 RGB（`0..255`） |
| `margin_mm` | `number \| null` | `None` | 毫米单位边距；同时设 `margin_relative` 时优先相对值 |
| `margin_relative` | `number \| null` | `0.05` | 相对最终画布比例，`>= 0` 且 `< 0.5` |
| `blurred_background` | `bool` | `true` | 是否启用原图模糊背景 |
| `blur_radius` | `integer` | `100` | 高斯模糊半径 |
| `blur_extra_scale` | `number` | `1.5` | 背景额外放大比例，防止模糊边缘露底 |
| `blur_fit_mode` | `string` | `"cover"` | `cover` 或 `contain` |

### `[photo]`

| 键 | 类型 | 默认值 | 取值与说明 |
| --- | --- | --- | --- |
| `margin_unit` | `string \| null` | `None` | `relative` 或 `mm`；为空时按是否配置 `*_mm` 自动推断 |
| `margin_policy` | `string` | `"minimum_edge"` | `photo_aspect` 下 `mm` 边距策略：`minimum_edge`（保持比例）或 `equal_edges`（四边像素相等） |
| `margin_mm` | `number \| null` | `None` | 照片边距毫米值（未设时兼容回退到 `canvas.margin_mm`） |
| `margin_relative` | `number \| null` | `None` | 照片边距相对比例（未设时兼容回退到 `canvas.margin_relative`） |
| `corner_radius_mm` | `number \| null` | `None` | 圆角半径（毫米）；优先使用相对值 |
| `corner_radius_relative` | `number \| null` | `0.02` | 圆角半径（相对画布短边） |
| `shadow_enabled` | `bool` | `true` | 是否启用照片投影 |
| `shadow_offset_mm` | `[number, number] \| null` | `[2, 2]` | 投影偏移（毫米）；优先使用相对值 |
| `shadow_offset_relative` | `[number, number] \| null` | `[0.005, 0.005]` | 投影偏移（相对画布宽高） |
| `shadow_blur_radius` | `integer` | `10` | 投影模糊半径（像素）；优先使用相对值 |
| `shadow_blur_relative` | `number \| null` | `0.01` | 投影模糊半径（相对画布短边） |
| `shadow_color` | `[int, int, int, int]` | `[0, 0, 0, 64]` | 投影 RGBA（`0..255`） |

### `[text]`

| 键 | 类型 | 默认值 | 取值与说明 |
| --- | --- | --- | --- |
| `fields` | `list[string]` | `["DateTimeOriginal"]` | 要绘制的 EXIF 字段名列表（如 `Make`、`Model`、`LensModel`、`ExposureTime`、`FNumber`、`ISOSpeedRatings`、`FocalLength`） |
| `font_size_mm` | `number` | `5` | 字号（毫米）；优先使用 `font_size_relative` |
| `font_size_relative` | `number \| null` | `0.05` | 字号（相对画布短边） |
| `font_name` | `string` | `"assets/fonts/NotoSerifSC-VF.ttf"` | 字体文件路径 |
| `color` | `[int, int, int]` | `[255, 255, 255]` | 主文字 RGB（`0..255`） |
| `shadow_color` | `[int, int, int, int]` | `[220, 220, 220, 128]` | 文字描边/阴影 RGBA（`0..255`） |
| `alignment` | `string` | `"left"` | 多行对齐：`left`、`center`、`right` |
| `line_spacing` | `number` | `1.5` | 行距倍数 |
| `show_field_names` | `bool` | `false` | `true` 时输出 `字段名: 值`，`false` 时仅输出值 |
| `position_preset` | `string \| null` | `"center bottom"` | 水平（`left`/`center`/`right`）+ 空格 + 垂直（`top`/`middle`/`bottom`） |
| `margin_percent` | `number` | `0.05` | 相对画布边缘的百分比边距（仅在使用 `position_preset` 时生效） |

## 进一步阅读

[使用说明](usage.md) · [技术文档](tech/index.md) · [v2 Schema 规格](specs/spec-2026-12-27-config-schema.md)
