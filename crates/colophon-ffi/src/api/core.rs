use std::collections::{BTreeMap, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex, OnceLock};
use std::time::SystemTime;

use colophon_core::{
    builtin_profile, builtin_style, collect_input_images, list_builtin_profiles,
    list_builtin_styles, list_system_font_families, load_document_from_path, load_photo,
    render_preview_from_loaded, render_single_with_options, run_batch_cancellable, solve_layout,
    to_json_string, to_toml_string, validate_document, validate_style, ConfigDocument, LayoutZone,
    LoadedPhoto, PhotoMetadata, ProfileBody, Rect, RenderOptions, ResolvedLayout, StyleBody,
    StyleDocument, WarningCode, SCHEMA_VERSION, SUPPORTED_EXTENSIONS,
};

use crate::frb_generated::StreamSink;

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

/// Extracted EXIF metadata summary for display and template previews.
#[derive(Debug, Clone)]
pub struct PhotoMetadataDto {
    pub make: Option<String>,
    pub model: Option<String>,
    pub lens: Option<String>,
    pub focal_length: Option<String>,
    pub focal_length_35mm: Option<String>,
    pub aperture: Option<String>,
    pub shutter_speed: Option<String>,
    pub iso: Option<String>,
    pub date: Option<String>,
    pub datetime: Option<String>,
    pub orientation: u32,
    pub has_exif: bool,
}

/// Basic photo dimensions, ICC presence, and EXIF metadata.
#[derive(Debug, Clone)]
pub struct PhotoInfoDto {
    pub path: String,
    pub width: u32,
    pub height: u32,
    pub has_icc: bool,
    pub metadata: PhotoMetadataDto,
}

/// Rendered element bounding box on the preview thumbnail canvas.
#[derive(Debug, Clone)]
pub struct PreviewElementBoxDto {
    pub index: u32,
    pub id: Option<String>,
    pub kind: String,
    pub zone: String,
    pub rect: LayoutRectDto,
    pub zone_rect: LayoutRectDto,
}

/// Same-kernel preview PNG, solved geometries, element boxes, and diagnostics.
#[derive(Debug, Clone)]
pub struct PreviewResultDto {
    pub png_bytes: Vec<u8>,
    pub preview_width: u32,
    pub preview_height: u32,
    pub full_layout: LayoutInspectionDto,
    pub preview_layout: LayoutInspectionDto,
    pub element_boxes: Vec<PreviewElementBoxDto>,
    pub metadata: PhotoMetadataDto,
    pub warnings: Vec<LayoutWarningDto>,
}

/// Parameters for starting a cancellable parallel batch export job.
#[derive(Debug, Clone)]
pub struct BatchExportRequestDto {
    pub job_id: String,
    pub input_paths: Vec<String>,
    pub output_dir: String,
    pub style_id_or_json: String,
    pub profile_ids_or_json: Vec<String>,
    pub filename_template: String,
    pub overwrite: bool,
    pub custom_vars: HashMap<String, String>,
    pub logo_search_dirs: Vec<String>,
}

/// Summary of one finished batch export item.
#[derive(Debug, Clone)]
pub struct BatchItemSummaryDto {
    pub source: String,
    pub output: String,
    pub profile_id: String,
    pub ok: bool,
    pub bytes_written: u64,
    pub error: Option<String>,
    pub warnings: Vec<LayoutWarningDto>,
}

/// Progress snapshot streamed to Flutter during batch export.
#[derive(Debug, Clone)]
pub struct BatchProgressDto {
    pub job_id: String,
    pub completed: u32,
    pub total: u32,
    pub succeeded: u32,
    pub failed: u32,
    pub cancelled: bool,
    pub done: bool,
    pub latest: Option<BatchItemSummaryDto>,
}

struct CachedPhoto {
    path: String,
    file_len: u64,
    modified: Option<SystemTime>,
    auto_orient: bool,
    loaded: Arc<LoadedPhoto>,
}

fn photo_cache() -> &'static Mutex<Option<CachedPhoto>> {
    static CACHE: OnceLock<Mutex<Option<CachedPhoto>>> = OnceLock::new();
    CACHE.get_or_init(|| Mutex::new(None))
}

fn cancel_registry() -> &'static Mutex<HashMap<String, Arc<AtomicBool>>> {
    static REGISTRY: OnceLock<Mutex<HashMap<String, Arc<AtomicBool>>>> = OnceLock::new();
    REGISTRY.get_or_init(|| Mutex::new(HashMap::new()))
}

struct CancelGuard {
    job_id: String,
}

impl Drop for CancelGuard {
    fn drop(&mut self) {
        if let Ok(mut reg) = cancel_registry().lock() {
            reg.remove(&self.job_id);
        }
    }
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

/// List deduplicated, sorted font family names installed on the current system.
#[flutter_rust_bridge::frb(sync)]
pub fn list_system_fonts() -> Vec<String> {
    static FONTS: OnceLock<Vec<String>> = OnceLock::new();
    FONTS.get_or_init(list_system_font_families).clone()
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

/// Collect supported input image paths inside a directory, sorted by filename.
pub fn list_input_images(dir_path: String) -> Result<Vec<String>, String> {
    collect_input_images(Path::new(&dir_path))
        .map(|paths| {
            paths
                .into_iter()
                .map(|p| p.to_string_lossy().into_owned())
                .collect()
        })
        .map_err(|e| e.to_string())
}

/// Load a photo (with single-entry cache) and return its oriented dimensions, ICC flag, and EXIF.
pub fn read_photo_info(path: String) -> Result<PhotoInfoDto, String> {
    let loaded = load_photo_cached(&path, true)?;
    Ok(PhotoInfoDto {
        path,
        width: loaded.image.width(),
        height: loaded.image.height(),
        has_icc: loaded.icc_profile.is_some(),
        metadata: map_metadata(&loaded.metadata),
    })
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
    Ok(map_layout(layout))
}

/// Render a fast same-kernel preview PNG with element bounding boxes for interactive drag adjustment.
pub fn render_preview(
    image_path: String,
    style_id_or_json: String,
    profile_id_or_json: String,
    max_edge_px: u32,
    custom_vars: HashMap<String, String>,
    logo_search_dirs: Vec<String>,
) -> Result<PreviewResultDto, String> {
    let style = resolve_style_arg(&style_id_or_json)?;
    let profile = resolve_profile_arg(&profile_id_or_json)?;
    let loaded = load_photo_cached(&image_path, profile.metadata.auto_orient)?;
    let options = build_render_options(false, custom_vars, logo_search_dirs);

    let preview = render_preview_from_loaded(&loaded, &style, &profile, &options, max_edge_px)
        .map_err(|e| e.to_string())?;

    let element_boxes = preview
        .element_boxes
        .into_iter()
        .map(|b| PreviewElementBoxDto {
            index: b.index as u32,
            id: b.id,
            kind: b.kind,
            zone: layout_zone_name(b.zone).to_string(),
            rect: map_rect(b.rect),
            zone_rect: map_rect(b.zone_rect),
        })
        .collect();

    Ok(PreviewResultDto {
        png_bytes: preview.png_bytes,
        preview_width: preview.preview_width,
        preview_height: preview.preview_height,
        full_layout: map_layout(preview.full_layout),
        preview_layout: map_layout(preview.preview_layout),
        element_boxes,
        metadata: map_metadata(&preview.metadata),
        warnings: preview
            .warnings
            .into_iter()
            .map(|w| LayoutWarningDto {
                code: warning_code_name(&w.code).to_string(),
                message: w.message,
            })
            .collect(),
    })
}

/// Validate a `StyleBody` JSON string and serialize it as a v2 TOML `style` document.
#[flutter_rust_bridge::frb(sync)]
pub fn export_style_toml(style_json: String) -> Result<String, String> {
    let doc = build_style_document(&style_json)?;
    to_toml_string(&ConfigDocument::Style(doc)).map_err(|e| e.to_string())
}

/// Validate and save a `StyleBody` JSON string as a v2 `.toml` or `.json` style config file.
#[flutter_rust_bridge::frb(sync)]
pub fn save_style_config(path: String, style_json: String) -> Result<(), String> {
    let doc = ConfigDocument::Style(build_style_document(&style_json)?);
    let target = Path::new(&path);
    let ext = target
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_default();
    let content = match ext.as_str() {
        "toml" => to_toml_string(&doc).map_err(|e| e.to_string())?,
        "json" => to_json_string(&doc).map_err(|e| e.to_string())?,
        _ => {
            return Err(format!(
                "unsupported style config extension '.{ext}' (expected .toml or .json)"
            ));
        }
    };
    if let Some(parent) = target.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent)
                .map_err(|e| format!("failed to create directory '{}': {e}", parent.display()))?;
        }
    }
    fs::write(target, content)
        .map_err(|e| format!("failed to write style config '{}': {e}", target.display()))
}

/// Load and validate a v2 `.toml` or `.json` style config file and return its `StyleBody` JSON.
#[flutter_rust_bridge::frb(sync)]
pub fn load_style_config(path: String) -> Result<String, String> {
    let doc = load_document_from_path(Path::new(&path)).map_err(|e| e.to_string())?;
    validate_document(&doc).map_err(|e| e.to_string())?;
    match doc {
        ConfigDocument::Style(style_doc) => serde_json::to_string_pretty(&style_doc.body())
            .map_err(|e| format!("failed to serialize style JSON: {e}")),
        ConfigDocument::Profile(_) => Err("selected config file is a 'profile', expected 'style'".into()),
        ConfigDocument::Job(_) => Err("selected config file is a 'job', expected 'style'".into()),
    }
}

/// Export a single image using the active style and output profile.
pub fn export_single_photo(
    image_path: String,
    output_path: String,
    style_id_or_json: String,
    profile_id_or_json: String,
    overwrite: bool,
    custom_vars: HashMap<String, String>,
    logo_search_dirs: Vec<String>,
) -> Result<BatchItemSummaryDto, String> {
    let style = resolve_style_arg(&style_id_or_json)?;
    let profile = resolve_profile_arg(&profile_id_or_json)?;
    let options = build_render_options(overwrite, custom_vars, logo_search_dirs);
    let report = render_single_with_options(
        Path::new(&image_path),
        Path::new(&output_path),
        &style,
        &profile,
        &options,
    )
    .map_err(|e| e.to_string())?;

    Ok(BatchItemSummaryDto {
        source: report.source.to_string_lossy().into_owned(),
        output: report.output.to_string_lossy().into_owned(),
        profile_id: profile_label(&profile_id_or_json, &profile, 0),
        ok: true,
        bytes_written: report.bytes_written as u64,
        error: None,
        warnings: report
            .warnings
            .into_iter()
            .map(|w| LayoutWarningDto {
                code: warning_code_name(&w.code).to_string(),
                message: w.message,
            })
            .collect(),
    })
}

/// Execute a cancellable parallel batch export, streaming progress snapshots to Flutter.
pub fn start_batch_export(
    sink: StreamSink<BatchProgressDto>,
    request: BatchExportRequestDto,
) -> Result<(), String> {
    let style = resolve_style_arg(&request.style_id_or_json)?;
    if request.profile_ids_or_json.is_empty() {
        return Err("at least one output profile must be selected".into());
    }
    let mut profiles = Vec::with_capacity(request.profile_ids_or_json.len());
    for (idx, raw) in request.profile_ids_or_json.iter().enumerate() {
        let profile = resolve_profile_arg(raw)?;
        let label = profile_label(raw, &profile, idx);
        profiles.push((label, profile));
    }

    let inputs: Vec<PathBuf> = request.input_paths.iter().map(PathBuf::from).collect();
    if inputs.is_empty() {
        return Err("no input images selected".into());
    }
    let output_dir = PathBuf::from(&request.output_dir);
    let options = build_render_options(
        request.overwrite,
        request.custom_vars,
        request.logo_search_dirs,
    );
    let total = (inputs.len() * profiles.len()) as u32;
    let job_id = request.job_id.clone();

    let cancel_flag = Arc::new(AtomicBool::new(false));
    {
        let mut reg = cancel_registry()
            .lock()
            .map_err(|_| "failed to lock batch cancel registry".to_string())?;
        reg.insert(job_id.clone(), Arc::clone(&cancel_flag));
    }
    let _guard = CancelGuard {
        job_id: job_id.clone(),
    };

    let last_counts = Mutex::new((0u32, 0u32, 0u32, false));
    let _results = run_batch_cancellable(
        &inputs,
        &output_dir,
        &style,
        &profiles,
        &request.filename_template,
        &options,
        &cancel_flag,
        |ev| {
            let latest = ev.latest.map(|item| {
                let (bytes_written, warnings) = match item.report {
                    Some(report) => (
                        report.bytes_written as u64,
                        report
                            .warnings
                            .into_iter()
                            .map(|w| LayoutWarningDto {
                                code: warning_code_name(&w.code).to_string(),
                                message: w.message,
                            })
                            .collect(),
                    ),
                    None => (0, Vec::new()),
                };
                BatchItemSummaryDto {
                    source: item.source.to_string_lossy().into_owned(),
                    output: item.output.to_string_lossy().into_owned(),
                    profile_id: item.profile_id,
                    ok: item.ok,
                    bytes_written,
                    error: item.error,
                    warnings,
                }
            });

            if let Ok(mut counts) = last_counts.lock() {
                *counts = (
                    ev.completed as u32,
                    ev.succeeded as u32,
                    ev.failed as u32,
                    ev.cancelled,
                );
            }

            let dto = BatchProgressDto {
                job_id: job_id.clone(),
                completed: ev.completed as u32,
                total: ev.total as u32,
                succeeded: ev.succeeded as u32,
                failed: ev.failed as u32,
                cancelled: ev.cancelled,
                done: false,
                latest,
            };
            if sink.add(dto).is_err() {
                cancel_flag.store(true, Ordering::Relaxed);
            }
        },
    );

    let (completed, succeeded, failed, cancelled) = last_counts
        .into_inner()
        .unwrap_or((0, 0, 0, cancel_flag.load(Ordering::Relaxed)));
    let _ = sink.add(BatchProgressDto {
        job_id,
        completed,
        total,
        succeeded,
        failed,
        cancelled: cancelled || cancel_flag.load(Ordering::Relaxed),
        done: true,
        latest: None,
    });
    Ok(())
}

/// Request cooperative cancellation of an active batch export job.
#[flutter_rust_bridge::frb(sync)]
pub fn cancel_batch_export(job_id: String) -> bool {
    if let Ok(reg) = cancel_registry().lock() {
        if let Some(flag) = reg.get(&job_id) {
            flag.store(true, Ordering::Relaxed);
            return true;
        }
    }
    false
}

fn load_photo_cached(path: &str, auto_orient: bool) -> Result<Arc<LoadedPhoto>, String> {
    let p = Path::new(path);
    let meta = fs::metadata(p).map_err(|e| format!("failed to inspect image '{path}': {e}"))?;
    let file_len = meta.len();
    let modified = meta.modified().ok();

    if let Ok(guard) = photo_cache().lock() {
        if let Some(cached) = guard.as_ref() {
            if cached.path == path
                && cached.file_len == file_len
                && cached.modified == modified
                && cached.auto_orient == auto_orient
            {
                return Ok(Arc::clone(&cached.loaded));
            }
        }
    }

    let loaded = Arc::new(load_photo(p, auto_orient).map_err(|e| e.to_string())?);
    if let Ok(mut guard) = photo_cache().lock() {
        *guard = Some(CachedPhoto {
            path: path.to_string(),
            file_len,
            modified,
            auto_orient,
            loaded: Arc::clone(&loaded),
        });
    }
    Ok(loaded)
}

fn build_style_document(style_json: &str) -> Result<StyleDocument, String> {
    let body: StyleBody =
        serde_json::from_str(style_json).map_err(|e| format!("invalid style JSON: {e}"))?;
    validate_style(&body).map_err(|e| e.to_string())?;
    Ok(StyleDocument {
        schema_version: SCHEMA_VERSION,
        meta: body.meta,
        frame: body.frame,
        background: body.background,
        photo: body.photo,
        elements: body.elements,
    })
}

fn build_render_options(
    overwrite: bool,
    custom_vars: HashMap<String, String>,
    logo_search_dirs: Vec<String>,
) -> RenderOptions {
    let mut vars = BTreeMap::new();
    for (k, v) in custom_vars {
        let key = k.trim();
        if !key.is_empty() {
            vars.insert(key.to_string(), v);
        }
    }
    RenderOptions {
        overwrite,
        custom_vars: vars,
        logo_search_dirs: logo_search_dirs.into_iter().map(PathBuf::from).collect(),
    }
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

fn profile_label(raw: &str, profile: &ProfileBody, idx: usize) -> String {
    if let Some(id) = profile.meta.as_ref().and_then(|m| m.id.clone()) {
        return id;
    }
    let trimmed = raw.trim();
    if !trimmed.starts_with('{') && !trimmed.is_empty() {
        return trimmed.to_string();
    }
    format!("profile-{idx}")
}

fn map_layout(layout: ResolvedLayout) -> LayoutInspectionDto {
    LayoutInspectionDto {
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
    }
}

fn map_metadata(meta: &PhotoMetadata) -> PhotoMetadataDto {
    PhotoMetadataDto {
        make: meta.make.clone(),
        model: meta.model.clone(),
        lens: meta.lens.clone(),
        focal_length: meta.focal_length.clone(),
        focal_length_35mm: meta.focal_length_35mm.clone(),
        aperture: meta.aperture.clone(),
        shutter_speed: meta.shutter_speed.clone(),
        iso: meta.iso.clone(),
        date: meta.date.clone(),
        datetime: meta.datetime.clone(),
        orientation: meta.orientation,
        has_exif: meta.has_exif,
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

fn layout_zone_name(zone: LayoutZone) -> &'static str {
    match zone {
        LayoutZone::BottomBar => "bottom_bar",
        LayoutZone::TopBar => "top_bar",
        LayoutZone::LeftBar => "left_bar",
        LayoutZone::RightBar => "right_bar",
        LayoutZone::Canvas => "canvas",
        LayoutZone::Photo => "photo",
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
    use std::time::UNIX_EPOCH;

    fn fixture_exif_path() -> PathBuf {
        Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/fixtures/sample_exif.jpg")
    }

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
        assert_eq!(styles.len(), 4);
        assert_eq!(profiles.len(), 5);
        assert!(styles.iter().any(|s| s.id == "gallery-bottom-bar"));
        assert!(styles.iter().any(|s| s.id == "postcard-date-overlay"));
        assert!(profiles.iter().any(|p| p.id == "print-4x6-300dpi"));
        assert!(profiles.iter().any(|p| p.id == "print-canon-kp108in-300dpi"));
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
        assert!(inspect_layout(
            1000,
            1000,
            "{not-json".to_string(),
            "print-4x6-300dpi".to_string()
        )
        .is_err());
    }

    #[test]
    fn read_photo_info_and_render_preview_work_on_fixture() {
        let fixture = fixture_exif_path();
        let path_str = fixture.to_string_lossy().into_owned();
        let info = read_photo_info(path_str.clone()).unwrap();
        assert!(info.width > 0 && info.height > 0);
        assert!(info.metadata.has_exif);

        let preview = render_preview(
            path_str,
            "gallery-bottom-bar".to_string(),
            "print-4x6-300dpi".to_string(),
            600,
            HashMap::new(),
            Vec::new(),
        )
        .unwrap();
        assert!(preview.png_bytes.starts_with(&[0x89, b'P', b'N', b'G']));
        assert!(preview.preview_width.max(preview.preview_height) <= 600);
        assert_eq!(preview.full_layout.canvas_width, 1800);
        assert_eq!(preview.full_layout.canvas_height, 1200);
        assert!(!preview.element_boxes.is_empty());
    }

    #[test]
    fn style_toml_and_disk_config_round_trip() {
        let style_json = get_style_preset_json("gallery-bottom-bar".to_string()).unwrap();
        let toml_text = export_style_toml(style_json.clone()).unwrap();
        assert!(toml_text.contains("kind = \"style\""));
        assert!(toml_text.contains("schema_version = 2"));

        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("colophon_ffi_style_{nanos}"));
        let toml_path = dir.join("custom.toml");
        save_style_config(toml_path.to_string_lossy().into_owned(), style_json).unwrap();
        let loaded = load_style_config(toml_path.to_string_lossy().into_owned()).unwrap();
        assert!(loaded.contains("gallery-bottom-bar"));
        let _ = fs::remove_dir_all(dir);
    }

    #[test]
    fn cancel_batch_export_toggles_registered_job() {
        assert!(!cancel_batch_export("non-existent-job".to_string()));
        let flag = Arc::new(AtomicBool::new(false));
        cancel_registry()
            .lock()
            .unwrap()
            .insert("active-job".to_string(), Arc::clone(&flag));
        assert!(cancel_batch_export("active-job".to_string()));
        assert!(flag.load(Ordering::Relaxed));
        cancel_registry().lock().unwrap().remove("active-job");
    }

    #[test]
    fn list_system_fonts_returns_sorted_families() {
        let fonts = list_system_fonts();
        assert!(!fonts.is_empty());
        let mut sorted = fonts.clone();
        sorted.sort();
        sorted.dedup();
        assert_eq!(fonts, sorted);
    }

    #[test]
    fn export_single_photo_writes_output_file() {
        let fixture = fixture_exif_path();
        let nanos = SystemTime::now()
            .duration_since(UNIX_EPOCH)
            .unwrap()
            .as_nanos();
        let dir = std::env::temp_dir().join(format!("colophon_ffi_single_{nanos}"));
        let out = dir.join("single.jpeg");
        let summary = export_single_photo(
            fixture.to_string_lossy().into_owned(),
            out.to_string_lossy().into_owned(),
            "minimal-white".to_string(),
            "social-2048-srgb".to_string(),
            true,
            HashMap::new(),
            Vec::new(),
        )
        .unwrap();
        assert!(summary.ok);
        assert!(summary.bytes_written > 0);
        assert!(Path::new(&summary.output).is_file());
        let _ = fs::remove_dir_all(dir);
    }
}
