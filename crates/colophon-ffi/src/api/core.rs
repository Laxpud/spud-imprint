use colophon_core::{
    builtin_profile, builtin_style, list_builtin_profiles, list_builtin_styles, solve_layout,
    ProfileBody, Rect, StyleBody, WarningCode, SCHEMA_VERSION, SUPPORTED_EXTENSIONS,
};

/// Initialize default FRB runtime utilities (logging/panic hook).
#[flutter_rust_bridge::frb(init)]
pub fn init_app() {
    flutter_rust_bridge::setup_default_user_utils();
}

/// Basic metadata describing the linked `colophon-core` library.
#[derive(Debug, Clone)]
pub struct CoreInfo {
    pub version: String,
    pub schema_version: u32,
    pub supported_extensions: Vec<String>,
}

/// Summary of a built-in style or output profile preset.
#[derive(Debug, Clone)]
pub struct PresetSummary {
    pub id: String,
    pub name: String,
    pub description: String,
}

/// Pixel rectangle within the solved output canvas.
#[derive(Debug, Clone)]
pub struct LayoutRectDto {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

/// Non-blocking layout or export warning reported by `colophon-core`.
#[derive(Debug, Clone)]
pub struct LayoutWarningDto {
    pub code: String,
    pub message: String,
}

/// Solved output geometry and DPI diagnostics returned across FFI.
#[derive(Debug, Clone)]
pub struct LayoutInspectionDto {
    pub canvas_width: u32,
    pub canvas_height: u32,
    pub photo_rect: LayoutRectDto,
    pub top_bar: LayoutRectDto,
    pub right_bar: LayoutRectDto,
    pub bottom_bar: LayoutRectDto,
    pub left_bar: LayoutRectDto,
    pub target_dpi: Option<f64>,
    pub effective_dpi: Option<f64>,
    pub warnings: Vec<LayoutWarningDto>,
}

/// Return version, schema version, and supported input image extensions.
#[flutter_rust_bridge::frb(sync)]
pub fn get_core_info() -> CoreInfo {
    CoreInfo {
        version: env!("CARGO_PKG_VERSION").to_string(),
        schema_version: SCHEMA_VERSION,
        supported_extensions: SUPPORTED_EXTENSIONS
            .iter()
            .map(|ext| (*ext).to_string())
            .collect(),
    }
}

/// List built-in visual style presets.
#[flutter_rust_bridge::frb(sync)]
pub fn list_style_presets() -> Vec<PresetSummary> {
    list_builtin_styles()
        .iter()
        .map(|p| PresetSummary {
            id: p.id.to_string(),
            name: p.name.to_string(),
            description: p.description.to_string(),
        })
        .collect()
}

/// List built-in output profile presets.
#[flutter_rust_bridge::frb(sync)]
pub fn list_profile_presets() -> Vec<PresetSummary> {
    list_builtin_profiles()
        .iter()
        .map(|p| PresetSummary {
            id: p.id.to_string(),
            name: p.name.to_string(),
            description: p.description.to_string(),
        })
        .collect()
}

/// Serialize a built-in style preset as pretty-printed JSON.
#[flutter_rust_bridge::frb(sync)]
pub fn get_style_preset_json(id: String) -> Result<String, String> {
    let style = builtin_style(&id)
        .ok_or_else(|| format!("unknown built-in style preset: '{id}'"))?;
    serde_json::to_string_pretty(&style).map_err(|e| format!("failed to serialize style: {e}"))
}

/// Serialize a built-in output profile preset as pretty-printed JSON.
#[flutter_rust_bridge::frb(sync)]
pub fn get_profile_preset_json(id: String) -> Result<String, String> {
    let profile = builtin_profile(&id)
        .ok_or_else(|| format!("unknown built-in profile preset: '{id}'"))?;
    serde_json::to_string_pretty(&profile).map_err(|e| format!("failed to serialize profile: {e}"))
}

/// Solve canvas geometry, photo placement, bar regions, and DPI warnings.
///
/// Both `style_id_or_json` and `profile_id_or_json` accept either a built-in preset ID
/// or a JSON-encoded `StyleBody` / `ProfileBody` object.
pub fn inspect_layout(
    source_width: u32,
    source_height: u32,
    style_id_or_json: String,
    profile_id_or_json: String,
) -> Result<LayoutInspectionDto, String> {
    let style = resolve_style_arg(&style_id_or_json)?;
    let profile = resolve_profile_arg(&profile_id_or_json)?;
    let layout = solve_layout(source_width, source_height, &style, &profile)
        .map_err(|e| e.to_string())?;

    Ok(LayoutInspectionDto {
        canvas_width: layout.canvas_width,
        canvas_height: layout.canvas_height,
        photo_rect: map_rect(layout.photo_rect),
        top_bar: map_rect(layout.top_bar),
        right_bar: map_rect(layout.right_bar),
        bottom_bar: map_rect(layout.bottom_bar),
        left_bar: map_rect(layout.left_bar),
        target_dpi: layout.target_dpi,
        effective_dpi: layout.effective_dpi,
        warnings: layout
            .warnings
            .into_iter()
            .map(|w| LayoutWarningDto {
                code: warning_code_name(&w.code).to_string(),
                message: w.message,
            })
            .collect(),
    })
}

fn resolve_style_arg(raw: &str) -> Result<StyleBody, String> {
    let trimmed = raw.trim();
    if trimmed.starts_with('{') {
        serde_json::from_str(trimmed).map_err(|e| format!("invalid style JSON: {e}"))
    } else {
        builtin_style(trimmed)
            .ok_or_else(|| format!("unknown built-in style preset: '{trimmed}'"))
    }
}

fn resolve_profile_arg(raw: &str) -> Result<ProfileBody, String> {
    let trimmed = raw.trim();
    if trimmed.starts_with('{') {
        serde_json::from_str(trimmed).map_err(|e| format!("invalid profile JSON: {e}"))
    } else {
        builtin_profile(trimmed)
            .ok_or_else(|| format!("unknown built-in profile preset: '{trimmed}'"))
    }
}

fn map_rect(rect: Rect) -> LayoutRectDto {
    LayoutRectDto {
        x: rect.x,
        y: rect.y,
        width: rect.width,
        height: rect.height,
    }
}

fn warning_code_name(code: &WarningCode) -> &'static str {
    match code {
        WarningCode::EffectiveDpiBelowThreshold { .. } => "effective_dpi_below_threshold",
        WarningCode::FileSizeLimitExceeded { .. } => "file_size_limit_exceeded",
        WarningCode::MissingExifFields { .. } => "missing_exif_fields",
        WarningCode::LogoNotFound { .. } => "logo_not_found",
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn core_info_reports_v2_schema() {
        let info = get_core_info();
        assert_eq!(info.schema_version, SCHEMA_VERSION);
        assert!(!info.version.is_empty());
        assert!(info.supported_extensions.contains(&"jpg".to_string()));
        assert!(info.supported_extensions.contains(&"png".to_string()));
    }

    #[test]
    fn preset_lists_match_core_builtins() {
        let styles = list_style_presets();
        let profiles = list_profile_presets();
        assert_eq!(styles.len(), 3);
        assert_eq!(profiles.len(), 4);
        assert!(styles.iter().any(|s| s.id == "gallery-bottom-bar"));
        assert!(profiles.iter().any(|p| p.id == "print-4x6-300dpi"));
    }

    #[test]
    fn preset_json_round_trips_through_inspect_layout() {
        let style_json = get_style_preset_json("gallery-bottom-bar".to_string()).unwrap();
        let profile_json = get_profile_preset_json("print-4x6-300dpi".to_string()).unwrap();

        let by_id = inspect_layout(
            6000,
            4000,
            "gallery-bottom-bar".to_string(),
            "print-4x6-300dpi".to_string(),
        )
        .unwrap();
        let by_json = inspect_layout(6000, 4000, style_json, profile_json).unwrap();

        assert_eq!(by_id.canvas_width, 1800);
        assert_eq!(by_id.canvas_height, 1200);
        assert_eq!(by_id.canvas_width, by_json.canvas_width);
        assert_eq!(by_id.canvas_height, by_json.canvas_height);
        assert_eq!(by_id.photo_rect.width, by_json.photo_rect.width);
        assert_eq!(by_id.photo_rect.height, by_json.photo_rect.height);
        assert!(by_id.warnings.is_empty());
    }

    #[test]
    fn inspect_layout_reports_low_dpi_warning() {
        let profile_json = get_profile_preset_json("print-4x6-300dpi".to_string())
            .unwrap()
            .replace("\"allow_upscale\": false", "\"allow_upscale\": true");
        let result = inspect_layout(
            900,
            600,
            "gallery-bottom-bar".to_string(),
            profile_json,
        )
        .unwrap();

        assert_eq!(result.canvas_width, 1800);
        assert_eq!(result.canvas_height, 1200);
        assert_eq!(result.target_dpi, Some(300.0));
        assert!(result.effective_dpi.unwrap() < 240.0);
        assert!(result
            .warnings
            .iter()
            .any(|w| w.code == "effective_dpi_below_threshold"));
    }

    #[test]
    fn unknown_preset_and_invalid_json_return_errors() {
        assert!(get_style_preset_json("missing".to_string()).is_err());
        assert!(get_profile_preset_json("missing".to_string()).is_err());
        assert!(inspect_layout(1000, 1000, "{not-json".to_string(), "print-4x6-300dpi".to_string()).is_err());
    }
}
