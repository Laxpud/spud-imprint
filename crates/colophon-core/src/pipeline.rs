use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use rayon::prelude::*;
use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::color::{process_icc_rgba8, ColorError};
use crate::elements::{render_elements_rgba, ElementsError};
use crate::export::{encode_image, ExportError};
use crate::geometry::{solve_layout, GeometryError, LayoutWarning, ResolvedLayout};
use crate::imaging::{load_photo, render_frame_rgba, ImagingError};
use crate::metadata::{apply_exif_policy, MetadataError, PhotoMetadata};
use crate::schema::{ProfileBody, StyleBody, TargetConfig};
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
