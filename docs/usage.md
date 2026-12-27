# 使用说明

适用范围：Python CLI 原型（`v0.1.0-python-prototype` / `e4fe2c7`）。开始前请先按 [中文 README](../README.zh-CN.md)（或[英文 README](../README.md)）完成本地环境准备。

日常建议将个人配置与待测照片放在被 Git 忽略的 `local/` 目录中（例如 `local/real-tests/input/`、`local/real-tests/output/` 与 `local/config.toml`），不要直接修改 `examples/config.example.toml`。

## 批量处理目录

准备：包含支持格式图片的输入目录（如 `local/real-tests/input/`），以及配置文件（可复制 `examples/config.example.toml` 到 `local/config.toml`）。

操作：

```powershell
python -m spud_imprint batch `
  --input .\local\real-tests\input `
  --output .\local\real-tests\output `
  --config .\local\config.toml
```

结果：扫描输入目录中的支持图片，按配置生成画布、模糊背景、圆角、阴影与 EXIF 文字并导出到输出目录；默认文件名会追加 `_uniform_watermark` 后缀（例如 `P1074931.jpg` → `P1074931_uniform_watermark.jpeg`）。单图失败时会在终端打印 `ERR` 并继续处理其余图片。

### 预演与详情选项

| 选项 | 用途 | 调整后的影响 |
| --- | --- | --- |
| `--dry-run` | 执行前查看计划处理的输入与输出路径 | 不写入任何导出文件 |
| `--verbose` | 显示实际生效的配置、模板与输入输出路径 | 增加终端排查信息 |

## 生成单张预览图

准备：一张输入图片和一份配置或内置模板。

操作：

```powershell
python -m spud_imprint preview `
  --input .\local\real-tests\input\P1074931.jpg `
  --output .\local\preview.jpeg `
  --config .\examples\config.example.toml
```

结果：使用与 `batch` 相同的渲染流程生成单张图片。输出文件后缀会自动对齐配置中的导出格式（例如 `format = "JPEG"` 时导出 `.jpeg`）。

## 使用模板并覆盖参数

准备：从内置模板 `templates/`（`classic`、`minimal`、`poster-16x9`）中选择样式。

操作：单独使用模板，或同时传入 `--config` 覆盖局部字段：

```powershell
python -m spud_imprint preview `
  --input .\local\real-tests\input\P1074931.jpg `
  --output .\local\preview.jpeg `
  --template minimal

python -m spud_imprint batch `
  --input .\local\real-tests\input `
  --output .\local\real-tests\output `
  --template poster-16x9 `
  --config .\local\config.toml
```

结果：配置按“内置默认值 → 模板 → 个人配置文件”顺序生效，同名字段以个人配置文件为准。

## 校验配置文件

准备：待检查的 TOML 配置文件（或模板名）。

操作：

```powershell
python -m spud_imprint validate-config --config .\examples\config.example.toml
```

默认不检查输入目录是否存在；若要一并检查，显式加上 `--input`：

```powershell
python -m spud_imprint validate-config `
  --config .\examples\config.example.toml `
  --input .\local\real-tests\input
```

结果：合法时输出 `Config OK`（退出码 `0`）；失败时一次性列出字段路径与错误原因（退出码 `2`）。

## 常见问题

### 提示找不到字体文件

示例配置使用相对路径 `assets/fonts/NotoSerifSC-VF.ttf`。请在仓库根目录运行命令，或在个人配置里填写可访问的字体绝对路径。

### 导出文件后缀与 `--output` 指定的不一致

导出后缀会自动对齐配置的 `batch.format`（如 `JPEG` → `.jpeg`、`PNG` → `.png`、`WEBP` → `.webp`）。如需改变后缀，请修改配置文件中的 `format`。

### 输入目录里的部分图片没有被处理

CLI 仅扫描 `.jpg`、`.jpeg`、`.png`、`.bmp`、`.tiff`、`.tif`。其他扩展名或子目录中的文件会被跳过。

## 进一步阅读

[CLI 与配置参考](reference.md) · [技术文档](tech/index.md) · [返回 README](../README.zh-CN.md)
