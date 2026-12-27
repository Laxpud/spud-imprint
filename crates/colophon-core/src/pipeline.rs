use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

use image::codecs::png::{CompressionType, FilterType as PngFilterType, PngEncoder};
use image::{ColorType, ImageEncoder};
use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::color::{process_icc_rgba8, ColorError};
use crate::elements::{
    render_elements_rgba, render_elements_rgba_with_bounds, ElementsError, RenderedElementBox,
};
use crate::export::{encode_image, ExportError};
use crate::geometry::{solve_layout, GeometryError, LayoutWarning, Rect, ResolvedLayout};
use crate::imaging::{load_photo, render_frame_rgba, resize_rgba_lanczos3, ImagingError, LoadedPhoto};
use crate::metadata::{apply_exif_policy, MetadataError, PhotoMetadata};
use crate::schema::{
    BackgroundConfig, ElementConfig, Length, LengthUnit, ProfileBody, StyleBody, TargetConfig,
};
use crate::validation::{validate_pair, ValidationError};

pub const SUPPORTED_EXTENSIONS: &[&str] = &["jpg", "jpeg", "png", "bmp", "tiff", "tif"];

#[derive(Debug, Error)]
pub enum PipelineError {
    #[error("input file does not exist: '{0}'")]
    InputNotFound(String),
    #[error("output file already exists (pass --overwrite to replace): '{0}'")]
    OutputExists(String),
    #[error("IO error on '{path}': {source}")]
    Io {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("{0}")]
    Validation(#[from] ValidationError),
    #[error("{0}")]
    Geometry(#[from] GeometryError),
    #[error("{0}")]
    Imaging(#[from] ImagingError),
    #[error("{0}")]
    Elements(#[from] ElementsError),
    #[error("{0}")]
    Color(#[from] ColorError),
    #[error("{0}")]
    Export(#[from] ExportError),
    #[error("{0}")]
    Metadata(#[from] MetadataError),
}

#[derive(Debug, Clone, Default)]
pub struct RenderOptions {
    pub overwrite: bool,
    pub custom_vars: BTreeMap<String, String>,
    pub logo_search_dirs: Vec<PathBuf>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct RenderReport {
    pub source: PathBuf,
    pub output: PathBuf,
    pub profile_id: String,
    pub layout: ResolvedLayout,
    pub metadata: PhotoMetadata,
    pub bytes_written: usize,
    pub final_quality: Option<u8>,
    pub warnings: Vec<LayoutWarning>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BatchItemResult {
    pub source: PathBuf,
    pub output: PathBuf,
    pub profile_id: String,
    pub ok: bool,
    pub dry_run: bool,
    pub report: Option<RenderReport>,
    pub error: Option<String>,
}

/// Output produced by the same-kernel thumbnail preview renderer.
#[derive(Debug, Clone)]
pub struct PreviewOutput {
    pub png_bytes: Vec<u8>,
    pub preview_width: u32,
    pub preview_height: u32,
    pub full_layout: ResolvedLayout,
    pub preview_layout: ResolvedLayout,
    pub element_boxes: Vec<RenderedElementBox>,
    pub metadata: PhotoMetadata,
    pub warnings: Vec<LayoutWarning>,
}

/// Progress snapshot emitted during cancellable parallel batch export.
#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct BatchProgressEvent {
    pub completed: usize,
    pub total: usize,
    pub succeeded: usize,
    pub failed: usize,
    pub cancelled: bool,
    pub latest: Option<BatchItemResult>,
}

/// Collect supported image files inside a directory, sorted by filename.
pub fn collect_input_images(input_dir: &Path) -> Result<Vec<PathBuf>, PipelineError> {
    if !input_dir.is_dir() {
        return Err(PipelineError::InputNotFound(input_dir.display().to_string()));
    }
    let mut files = Vec::new();
    let entries = fs::read_dir(input_dir).map_err(|source| PipelineError::Io {
        path: input_dir.display().to_string(),
        source,
    })?;
    for entry in entries {
        let entry = entry.map_err(|source| PipelineError::Io {
            path: input_dir.display().to_string(),
            source,
        })?;
        let path = entry.path();
        if !path.is_file() {
            continue;
        }
        let ext = path
            .extension()
            .and_then(|e| e.to_str())
            .map(|e| e.to_ascii_lowercase())
            .unwrap_or_default();
        if SUPPORTED_EXTENSIONS.contains(&ext.as_str()) {
            files.push(path);
        }
    }
    files.sort();
    Ok(files)
}

/// Render a single image using default render options (no custom vars or extra logo dirs).
pub fn render_single(
    input_path: &Path,
    output_path: &Path,
    style: &StyleBody,
    profile: &ProfileBody,
    overwrite: bool,
) -> Result<RenderReport, PipelineError> {
    render_single_with_options(
        input_path,
        output_path,
        style,
        profile,
        &RenderOptions {
            overwrite,
            ..RenderOptions::default()
        },
    )
}

/// Render a single image with custom variables and SVG logo search directories.
pub fn render_single_with_options(
    input_path: &Path,
    output_path: &Path,
    style: &StyleBody,
    profile: &ProfileBody,
    options: &RenderOptions,
) -> Result<RenderReport, PipelineError> {
    validate_pair(style, profile)?;
    if !input_path.is_file() {
        return Err(PipelineError::InputNotFound(input_path.display().to_string()));
    }

    let final_output = normalize_output_extension(output_path, profile.export.format.extension());
    if final_output.exists() && !options.overwrite {
        return Err(PipelineError::OutputExists(final_output.display().to_string()));
    }

    let mut loaded = load_photo(input_path, profile.metadata.auto_orient)?;
    let layout = solve_layout(loaded.image.width(), loaded.image.height(), style, profile)?;

    let icc_policy = profile.color.effective_icc_policy(&profile.target);
    let custom_icc = profile.color.icc_profile_path.as_deref().map(Path::new);
    let src_w = loaded.image.width();
    let src_h = loaded.image.height();
    let out_icc = process_icc_rgba8(
        loaded.image.as_mut(),
        src_w,
        src_h,
        loaded.icc_profile.as_deref(),
        icc_policy,
        custom_icc,
    )?;

    let mut rendered = render_frame_rgba(&loaded.image, style, &layout)?;
    let element_warnings = render_elements_rgba(
        &mut rendered,
        style,
        &layout,
        &loaded.metadata,
        &options.custom_vars,
        &options.logo_search_dirs,
    )?;

    let (max_size_kb, min_quality) = match &profile.target {
        TargetConfig::Social(s) => (s.max_file_size_kb, s.min_quality),
        _ => (None, profile.export.quality),
    };
    let write_dpi = profile.export.effective_write_dpi(&profile.target);
    let encoded = encode_image(
        &rendered,
        &profile.export,
        write_dpi,
        layout.target_dpi,
        out_icc.as_deref(),
        max_size_kb,
        min_quality,
    )?;

    let exif_policy = profile.metadata.effective_exif_policy(&profile.target);
    let final_bytes = apply_exif_policy(
        input_path,
        encoded.bytes,
        profile.export.format,
        exif_policy,
        loaded.oriented,
    )?;

    if let Some(parent) = final_output.parent() {
        if !parent.as_os_str().is_empty() {
            fs::create_dir_all(parent).map_err(|source| PipelineError::Io {
                path: parent.display().to_string(),
                source,
            })?;
        }
    }
    fs::write(&final_output, &final_bytes).map_err(|source| PipelineError::Io {
        path: final_output.display().to_string(),
        source,
    })?;

    let mut warnings = layout.warnings.clone();
    warnings.extend(element_warnings);
    warnings.extend(encoded.warnings);

    Ok(RenderReport {
        source: input_path.to_path_buf(),
        output: final_output,
        profile_id: profile_id_label(profile),
        layout,
        metadata: loaded.metadata,
        bytes_written: final_bytes.len(),
        final_quality: encoded.final_quality,
        warnings,
    })
}

/// Render a fast same-kernel preview thumbnail directly from an image path.
pub fn render_preview(
    input_path: &Path,
    style: &StyleBody,
    profile: &ProfileBody,
    options: &RenderOptions,
    max_edge_px: u32,
) -> Result<PreviewOutput, PipelineError> {
    if !input_path.is_file() {
        return Err(PipelineError::InputNotFound(input_path.display().to_string()));
    }
    let loaded = load_photo(input_path, profile.metadata.auto_orient)?;
    render_preview_from_loaded(&loaded, style, profile, options, max_edge_px)
}

/// Render a fast same-kernel preview thumbnail from an already loaded/cached photo.
pub fn render_preview_from_loaded(
    loaded: &LoadedPhoto,
    style: &StyleBody,
    profile: &ProfileBody,
    options: &RenderOptions,
    max_edge_px: u32,
) -> Result<PreviewOutput, PipelineError> {
    validate_pair(style, profile)?;

    let src_w = loaded.image.width();
    let src_h = loaded.image.height();
    let full_layout = solve_layout(src_w, src_h, style, profile)?;

    let max_dim = full_layout.canvas_width.max(full_layout.canvas_height).max(1);
    let scale = (max_edge_px.max(64) as f64 / max_dim as f64).min(1.0);
    let preview_layout = scale_layout(&full_layout, scale);
    let preview_style = scale_style_px_lengths(style, scale);

    // Downsample preview source conservatively so high-megapixel images render interactively.
    let target_long = preview_layout
        .photo_rect
        .width
        .max(preview_layout.photo_rect.height)
        .saturating_mul(2)
        .max(64);
    let src_long = src_w.max(src_h);
    let mut preview_src = if src_long > target_long {
        let s = target_long as f64 / src_long as f64;
        let dst_w = (src_w as f64 * s).round().max(1.0) as u32;
        let dst_h = (src_h as f64 * s).round().max(1.0) as u32;
        resize_rgba_lanczos3(&loaded.image, dst_w, dst_h)?
    } else {
        loaded.image.clone()
    };

    let icc_policy = profile.color.effective_icc_policy(&profile.target);
    let custom_icc = profile.color.icc_profile_path.as_deref().map(Path::new);
    let pw = preview_src.width();
    let ph = preview_src.height();
    let _ = process_icc_rgba8(
        preview_src.as_mut(),
        pw,
        ph,
        loaded.icc_profile.as_deref(),
        icc_policy,
        custom_icc,
    )?;

    let mut rendered = render_frame_rgba(&preview_src, &preview_style, &preview_layout)?;
    let (element_warnings, element_boxes) = render_elements_rgba_with_bounds(
        &mut rendered,
        &preview_style,
        &preview_layout,
        &loaded.metadata,
        &options.custom_vars,
        &options.logo_search_dirs,
    )?;

    let preview_width = rendered.width();
    let preview_height = rendered.height();
    let mut png_bytes = Vec::new();
    let encoder = PngEncoder::new_with_quality(
        &mut png_bytes,
        CompressionType::Fast,
        PngFilterType::Adaptive,
    );
    encoder
        .write_image(
            rendered.as_raw(),
            preview_width,
            preview_height,
            ColorType::Rgba8.into(),
        )
        .map_err(ExportError::Encode)?;

    let mut warnings = full_layout.warnings.clone();
    warnings.extend(element_warnings);

    Ok(PreviewOutput {
        png_bytes,
        preview_width,
        preview_height,
        full_layout,
        preview_layout,
        element_boxes,
        metadata: loaded.metadata.clone(),
        warnings,
    })
}

/// Process all `(input × profile)` tasks in parallel with cooperative cancellation and progress callbacks.
#[allow(clippy::too_many_arguments)]
pub fn run_batch_cancellable<F>(
    inputs: &[PathBuf],
    output_dir: &Path,
    style: &StyleBody,
    profiles: &[(String, ProfileBody)],
    filename_template: &str,
    options: &RenderOptions,
    cancel_flag: &AtomicBool,
    on_progress: F,
) -> Vec<BatchItemResult>
where
    F: Fn(BatchProgressEvent) + Sync + Send,
{
    let mut tasks = Vec::with_capacity(inputs.len() * profiles.len());
    for input in inputs {
        for (profile_id, profile) in profiles {
            let output =
                planned_output_path(input, output_dir, profile_id, profile, filename_template);
            let idx = tasks.len();
            tasks.push((idx, input.clone(), profile_id.clone(), profile.clone(), output));
        }
    }

    let total = tasks.len();
    if total == 0 {
        return Vec::new();
    }

    on_progress(BatchProgressEvent {
        completed: 0,
        total,
        succeeded: 0,
        failed: 0,
        cancelled: cancel_flag.load(Ordering::Relaxed),
        latest: None,
    });

    struct ProgressState {
        completed: usize,
        succeeded: usize,
        failed: usize,
        slots: Vec<Option<BatchItemResult>>,
    }

    let state = Mutex::new(ProgressState {
        completed: 0,
        succeeded: 0,
        failed: 0,
        slots: vec![None; total],
    });

    tasks
        .into_par_iter()
        .for_each(|(idx, source, profile_id, profile, output)| {
            if cancel_flag.load(Ordering::Relaxed) {
                return;
            }
            let item = match render_single_with_options(&source, &output, style, &profile, options)
            {
                Ok(mut report) => {
                    report.profile_id = profile_id.clone();
                    BatchItemResult {
                        source,
                        output: report.output.clone(),
                        profile_id,
                        ok: true,
                        dry_run: false,
                        report: Some(report),
                        error: None,
                    }
                }
                Err(err) => BatchItemResult {
                    source,
                    output,
                    profile_id,
                    ok: false,
                    dry_run: false,
                    report: None,
                    error: Some(err.to_string()),
                },
            };

            let event = {
                let mut guard = state.lock().expect("progress mutex");
                guard.completed += 1;
                if item.ok {
                    guard.succeeded += 1;
                } else {
                    guard.failed += 1;
                }
                guard.slots[idx] = Some(item.clone());
                BatchProgressEvent {
                    completed: guard.completed,
                    total,
                    succeeded: guard.succeeded,
                    failed: guard.failed,
                    cancelled: cancel_flag.load(Ordering::Relaxed),
                    latest: Some(item),
                }
            };
            on_progress(event);
        });

    let guard = state.into_inner().expect("progress mutex");
    if cancel_flag.load(Ordering::Relaxed) {
        on_progress(BatchProgressEvent {
            completed: guard.completed,
            total,
            succeeded: guard.succeeded,
            failed: guard.failed,
            cancelled: true,
            latest: None,
        });
    }
    guard.slots.into_iter().flatten().collect()
}

fn scale_layout(full: &ResolvedLayout, scale: f64) -> ResolvedLayout {
    if (scale - 1.0).abs() < 1e-6 {
        return full.clone();
    }
    let scale_u32 = |v: u32, min: u32| -> u32 { (v as f64 * scale).round().max(min as f64) as u32 };
    let scale_i32 = |v: i32| -> i32 { (v as f64 * scale).round() as i32 };
    let scale_rect = |r: Rect, min_dim: u32| -> Rect {
        Rect {
            x: scale_i32(r.x),
            y: scale_i32(r.y),
            width: if r.width == 0 { 0 } else { scale_u32(r.width, min_dim) },
            height: if r.height == 0 { 0 } else { scale_u32(r.height, min_dim) },
        }
    };

    let canvas_width = scale_u32(full.canvas_width, 1);
    let canvas_height = scale_u32(full.canvas_height, 1);
    let mut photo_rect = scale_rect(full.photo_rect, 1);
    photo_rect.width = photo_rect.width.min(canvas_width);
    photo_rect.height = photo_rect.height.min(canvas_height);

    ResolvedLayout {
        canvas_width,
        canvas_height,
        photo_rect,
        top_bar: scale_rect(full.top_bar, 0),
        right_bar: scale_rect(full.right_bar, 0),
        bottom_bar: scale_rect(full.bottom_bar, 0),
        left_bar: scale_rect(full.left_bar, 0),
        target_dpi: full.target_dpi.map(|d| d * scale),
        effective_dpi: full.effective_dpi,
        warnings: Vec::new(),
    }
}

fn scale_style_px_lengths(style: &StyleBody, scale: f64) -> StyleBody {
    if (scale - 1.0).abs() < 1e-6 {
        return style.clone();
    }
    let scale_len = |len: Length| -> Length {
        if len.unit == LengthUnit::Px {
            Length::px(len.value * scale)
        } else {
            len
        }
    };

    let mut out = style.clone();
    out.frame.padding.top = scale_len(out.frame.padding.top);
    out.frame.padding.right = scale_len(out.frame.padding.right);
    out.frame.padding.bottom = scale_len(out.frame.padding.bottom);
    out.frame.padding.left = scale_len(out.frame.padding.left);

    if let BackgroundConfig::BlurredPhoto(bg) = &mut out.background {
        bg.blur_radius = scale_len(bg.blur_radius);
    }

    out.photo.corner_radius = scale_len(out.photo.corner_radius);
    out.photo.shadow.offset_x = scale_len(out.photo.shadow.offset_x);
    out.photo.shadow.offset_y = scale_len(out.photo.shadow.offset_y);
    out.photo.shadow.blur_radius = scale_len(out.photo.shadow.blur_radius);

    for elem in &mut out.elements {
        match elem {
            ElementConfig::Text(el) => {
                el.offset.x = scale_len(el.offset.x);
                el.offset.y = scale_len(el.offset.y);
                el.font_size = scale_len(el.font_size);
                el.letter_spacing = scale_len(el.letter_spacing);
                if let Some(shadow) = &mut el.shadow {
                    shadow.offset_x = scale_len(shadow.offset_x);
                    shadow.offset_y = scale_len(shadow.offset_y);
                    shadow.blur_radius = scale_len(shadow.blur_radius);
                }
                if let Some(backdrop) = &mut el.backdrop {
                    backdrop.padding_x = scale_len(backdrop.padding_x);
                    backdrop.padding_y = scale_len(backdrop.padding_y);
                    backdrop.blur_radius = scale_len(backdrop.blur_radius);
                }
                if let Some(stroke) = &mut el.stroke {
                    stroke.width = scale_len(stroke.width);
                    stroke.blur_radius = scale_len(stroke.blur_radius);
                }
            }
            ElementConfig::Logo(el) => {
                el.offset.x = scale_len(el.offset.x);
                el.offset.y = scale_len(el.offset.y);
                el.height = scale_len(el.height);
            }
            ElementConfig::Divider(el) => {
                el.offset.x = scale_len(el.offset.x);
                el.offset.y = scale_len(el.offset.y);
                el.length = scale_len(el.length);
                el.thickness = scale_len(el.thickness);
            }
        }
    }

    out
}

/// Process all `(input × profile)` tasks in parallel using default render options.
pub fn run_batch(
    inputs: &[PathBuf],
    output_dir: &Path,
    style: &StyleBody,
    profiles: &[(String, ProfileBody)],
    filename_template: &str,
    overwrite: bool,
    dry_run: bool,
) -> Vec<BatchItemResult> {
    run_batch_with_options(
        inputs,
        output_dir,
        style,
        profiles,
        filename_template,
        &RenderOptions {
            overwrite,
            ..RenderOptions::default()
        },
        dry_run,
    )
}

/// Process all `(input × profile)` tasks in parallel using `rayon`, preserving input order.
pub fn run_batch_with_options(
    inputs: &[PathBuf],
    output_dir: &Path,
    style: &StyleBody,
    profiles: &[(String, ProfileBody)],
    filename_template: &str,
    options: &RenderOptions,
    dry_run: bool,
) -> Vec<BatchItemResult> {
    let mut tasks = Vec::with_capacity(inputs.len() * profiles.len());
    for input in inputs {
        for (profile_id, profile) in profiles {
            let output =
                planned_output_path(input, output_dir, profile_id, profile, filename_template);
            tasks.push((input.clone(), profile_id.clone(), profile.clone(), output));
        }
    }

    if dry_run {
        return tasks
            .into_iter()
            .map(|(source, profile_id, _, output)| BatchItemResult {
                source,
                output,
                profile_id,
                ok: true,
                dry_run: true,
                report: None,
                error: None,
            })
            .collect();
    }

    tasks
        .into_par_iter()
        .map(|(source, profile_id, profile, output)| {
            match render_single_with_options(&source, &output, style, &profile, options) {
                Ok(mut report) => {
                    report.profile_id = profile_id.clone();
                    BatchItemResult {
                        source,
                        output: report.output.clone(),
                        profile_id,
                        ok: true,
                        dry_run: false,
                        report: Some(report),
                        error: None,
                    }
                }
                Err(err) => BatchItemResult {
                    source,
                    output,
                    profile_id,
                    ok: false,
                    dry_run: false,
                    report: None,
                    error: Some(err.to_string()),
                },
            }
        })
        .collect()
}

fn planned_output_path(
    input: &Path,
    output_dir: &Path,
    profile_id: &str,
    profile: &ProfileBody,
    filename_template: &str,
) -> PathBuf {
    let stem = input
        .file_stem()
        .and_then(|s| s.to_str())
        .unwrap_or("output");
    let ext = profile.export.format.extension();
    let rendered = filename_template
        .replace("{stem}", stem)
        .replace("{profile}", profile_id)
        .replace("{ext}", ext);
    let candidate = output_dir.join(rendered);
    normalize_output_extension(&candidate, ext)
}

fn normalize_output_extension(path: &Path, ext: &str) -> PathBuf {
    let matches = path
        .extension()
        .and_then(|s| s.to_str())
        .is_some_and(|s| s.eq_ignore_ascii_case(ext));
    if matches {
        path.to_path_buf()
    } else {
        path.with_extension(ext)
    }
}

fn profile_id_label(profile: &ProfileBody) -> String {
    profile
        .meta
        .as_ref()
        .and_then(|m| m.id.clone())
        .unwrap_or_else(|| "custom".to_string())
}
