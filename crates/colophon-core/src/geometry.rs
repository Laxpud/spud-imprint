use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::schema::{
    Length, LengthUnit, OriginalTarget, PaddingConfig, PrintTarget, ProfileBody, SocialTarget,
    StyleBody, TargetConfig, VideoTarget,
};
use crate::validation::{validate_pair, ValidationError};

#[derive(Debug, Error)]
pub enum GeometryError {
    #[error("source image dimensions must be positive, got {width}x{height}")]
    InvalidSourceDimensions { width: u32, height: u32 },
    #[error("{0}")]
    Validation(#[from] ValidationError),
    #[error("frame padding leaves no space for the photo on a {canvas_width}x{canvas_height} canvas")]
    InsufficientInnerArea {
        canvas_width: u32,
        canvas_height: u32,
    },
    #[error("invalid padding for original mode: {0}")]
    InvalidPadding(String),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
pub struct Rect {
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "code", rename_all = "snake_case")]
pub enum WarningCode {
    EffectiveDpiBelowThreshold {
        effective_dpi: f64,
        threshold: f64,
    },
    FileSizeLimitExceeded {
        target_kb: u32,
        actual_kb: u32,
        min_quality: u8,
    },
    MissingExifFields {
        element_id: Option<String>,
        fields: Vec<String>,
    },
    LogoNotFound {
        element_id: Option<String>,
        source: String,
    },
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct LayoutWarning {
    #[serde(flatten)]
    pub code: WarningCode,
    pub message: String,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
pub struct ResolvedLayout {
    pub canvas_width: u32,
    pub canvas_height: u32,
    pub photo_rect: Rect,
    pub top_bar: Rect,
    pub right_bar: Rect,
    pub bottom_bar: Rect,
    pub left_bar: Rect,
    pub target_dpi: Option<f64>,
    pub effective_dpi: Option<f64>,
    pub warnings: Vec<LayoutWarning>,
}

struct PaddingPx {
    top: u32,
    right: u32,
    bottom: u32,
    left: u32,
}

/// Solve final canvas dimensions, photo placement, bar regions, and print DPI warnings.
pub fn solve_layout(
    source_width: u32,
    source_height: u32,
    style: &StyleBody,
    profile: &ProfileBody,
) -> Result<ResolvedLayout, GeometryError> {
    if source_width == 0 || source_height == 0 {
        return Err(GeometryError::InvalidSourceDimensions {
            width: source_width,
            height: source_height,
        });
    }
    validate_pair(style, profile)?;

    let padding = &style.frame.padding;
    match &profile.target {
        TargetConfig::Print(target) => {
            solve_print(source_width, source_height, padding, target)
        }
        TargetConfig::Social(target) => {
            solve_social(source_width, source_height, padding, target)
        }
        TargetConfig::Video(target) => {
            solve_video(source_width, source_height, padding, target)
        }
        TargetConfig::Original(target) => {
            solve_original(source_width, source_height, padding, target)
        }
    }
}

fn solve_print(
    source_width: u32,
    source_height: u32,
    padding: &PaddingConfig,
    target: &PrintTarget,
) -> Result<ResolvedLayout, GeometryError> {
    let (canvas_w_mm, canvas_h_mm) = if let (Some(w), Some(h)) = (target.width_mm, target.height_mm)
    {
        let src_landscape = source_width >= source_height;
        let paper_landscape = w >= h;
        if target.auto_orient && src_landscape != paper_landscape {
            (h, w)
        } else {
            (w, h)
        }
    } else {
        let ratio = target
            .aspect
            .expect("validated aspect")
            .ratio(source_width, source_height);
        if let Some(long_mm) = target.long_edge_mm {
            if ratio >= 1.0 {
                (long_mm, long_mm / ratio)
            } else {
                (long_mm * ratio, long_mm)
            }
        } else {
            let short_mm = target.short_edge_mm.expect("validated short_edge_mm");
            if ratio >= 1.0 {
                (short_mm * ratio, short_mm)
            } else {
                (short_mm, short_mm / ratio)
            }
        }
    };

    let canvas_width = mm_to_px_u32(canvas_w_mm, target.dpi);
    let canvas_height = mm_to_px_u32(canvas_h_mm, target.dpi);
    let pad = resolve_padding_px(padding, canvas_width, canvas_height, Some(target.dpi));
    let (inner_w, inner_h) = inner_area(canvas_width, canvas_height, &pad)?;
    let photo_rect = fit_photo_in_inner(
        source_width,
        source_height,
        inner_w,
        inner_h,
        pad.left,
        pad.top,
        target.allow_upscale,
    );

    let photo_w_in = photo_rect.width as f64 / target.dpi;
    let photo_h_in = photo_rect.height as f64 / target.dpi;
    let eff_dpi_x = source_width as f64 / photo_w_in;
    let eff_dpi_y = source_height as f64 / photo_h_in;
    let effective_dpi = eff_dpi_x.min(eff_dpi_y);

    let mut warnings = Vec::new();
    if effective_dpi + 1e-6 < target.min_effective_dpi {
        warnings.push(LayoutWarning {
            code: WarningCode::EffectiveDpiBelowThreshold {
                effective_dpi,
                threshold: target.min_effective_dpi,
            },
            message: format!(
                "effective print DPI ({effective_dpi:.1}) is below threshold ({:.1})",
                target.min_effective_dpi
            ),
        });
    }

    Ok(build_layout(
        canvas_width,
        canvas_height,
        photo_rect,
        &pad,
        Some(target.dpi),
        Some(effective_dpi),
        warnings,
    ))
}

fn solve_social(
    source_width: u32,
    source_height: u32,
    padding: &PaddingConfig,
    target: &SocialTarget,
) -> Result<ResolvedLayout, GeometryError> {
    let ratio = target.aspect.ratio(source_width, source_height);
    let (max_w, max_h) = dimensions_for_long_edge(ratio, target.max_long_edge_px);
    let max_pad = resolve_padding_px(padding, max_w, max_h, None);
    let (max_inner_w, max_inner_h) = inner_area(max_w, max_h, &max_pad)?;

    // Never upscale for social delivery; if the source fits within the max inner box,
    // solve the smallest canvas at target aspect that still wraps the source and padding.
    let (canvas_width, canvas_height) = if source_width <= max_inner_w && source_height <= max_inner_h
    {
        let (cand_w, cand_h) = solve_original_canvas(source_width, source_height, padding, ratio)?;
        if cand_w.max(cand_h) <= target.max_long_edge_px {
            (cand_w, cand_h)
        } else {
            (max_w, max_h)
        }
    } else {
        (max_w, max_h)
    };

    let pad = resolve_padding_px(padding, canvas_width, canvas_height, None);
    let (inner_w, inner_h) = inner_area(canvas_width, canvas_height, &pad)?;
    let photo_rect = fit_photo_in_inner(
        source_width,
        source_height,
        inner_w,
        inner_h,
        pad.left,
        pad.top,
        false,
    );

    Ok(build_layout(
        canvas_width,
        canvas_height,
        photo_rect,
        &pad,
        None,
        None,
        Vec::new(),
    ))
}

fn solve_video(
    source_width: u32,
    source_height: u32,
    padding: &PaddingConfig,
    target: &VideoTarget,
) -> Result<ResolvedLayout, GeometryError> {
    let canvas_width = target.width_px;
    let canvas_height = target.height_px;
    let pad = resolve_padding_px(padding, canvas_width, canvas_height, None);
    let (inner_w, inner_h) = inner_area(canvas_width, canvas_height, &pad)?;
    let photo_rect = fit_photo_in_inner(
        source_width,
        source_height,
        inner_w,
        inner_h,
        pad.left,
        pad.top,
        target.allow_upscale,
    );

    Ok(build_layout(
        canvas_width,
        canvas_height,
        photo_rect,
        &pad,
        None,
        None,
        Vec::new(),
    ))
}

fn solve_original(
    source_width: u32,
    source_height: u32,
    padding: &PaddingConfig,
    target: &OriginalTarget,
) -> Result<ResolvedLayout, GeometryError> {
    let ratio = target.aspect.ratio(source_width, source_height);
    let (canvas_width, canvas_height) =
        solve_original_canvas(source_width, source_height, padding, ratio)?;
    let pad = resolve_padding_px(padding, canvas_width, canvas_height, None);
    let (inner_w, inner_h) = inner_area(canvas_width, canvas_height, &pad)?;

    // Original mode always preserves source pixels 1:1 without scaling.
    let offset_x = pad.left as i32 + (inner_w.saturating_sub(source_width) / 2) as i32;
    let offset_y = pad.top as i32 + (inner_h.saturating_sub(source_height) / 2) as i32;
    let photo_rect = Rect {
        x: offset_x,
        y: offset_y,
        width: source_width,
        height: source_height,
    };

    Ok(build_layout(
        canvas_width,
        canvas_height,
        photo_rect,
        &pad,
        None,
        None,
        Vec::new(),
    ))
}

fn solve_original_canvas(
    source_width: u32,
    source_height: u32,
    padding: &PaddingConfig,
    ratio: f64,
) -> Result<(u32, u32), GeometryError> {
    let (lr_ratio, lr_px) = sum_axis_padding(&padding.left, &padding.right);
    let (tb_ratio, tb_px) = sum_axis_padding(&padding.top, &padding.bottom);

    // Since ratio padding is proportional to short_edge = min(W, H):
    // W = s * short_w_factor, H = s * short_h_factor where short_edge = min(W, H).
    let (w_per_s, h_per_s) = if ratio >= 1.0 {
        (ratio, 1.0)
    } else {
        (1.0, 1.0 / ratio)
    };

    let denom_w = w_per_s - lr_ratio;
    let denom_h = h_per_s - tb_ratio;
    if denom_w <= 0.0 || denom_h <= 0.0 {
        return Err(GeometryError::InvalidPadding(
            "relative padding sum leaves no space for the photo".to_string(),
        ));
    }

    let s_for_w = (source_width as f64 + lr_px) / denom_w;
    let s_for_h = (source_height as f64 + tb_px) / denom_h;
    let short_edge = s_for_w.max(s_for_h);

    let mut canvas_width = (short_edge * w_per_s).ceil().max(1.0) as u32;
    let mut canvas_height = (short_edge * h_per_s).ceil().max(1.0) as u32;

    // Guard against rounding leaving inner box 1-2px short of the source.
    for _ in 0..8 {
        let pad = resolve_padding_px(padding, canvas_width, canvas_height, None);
        let fits_w = canvas_width.saturating_sub(pad.left + pad.right) >= source_width;
        let fits_h = canvas_height.saturating_sub(pad.top + pad.bottom) >= source_height;
        if fits_w && fits_h {
            break;
        }
        if ratio >= 1.0 {
            canvas_height += 1;
            canvas_width = (canvas_height as f64 * ratio).ceil().max(1.0) as u32;
        } else {
            canvas_width += 1;
            canvas_height = (canvas_width as f64 / ratio).ceil().max(1.0) as u32;
        }
    }

    Ok((canvas_width, canvas_height))
}

fn sum_axis_padding(a: &Length, b: &Length) -> (f64, f64) {
    let mut ratio = 0.0;
    let mut px = 0.0;
    for len in [a, b] {
        match len.unit {
            LengthUnit::Ratio => ratio += len.value,
            LengthUnit::Px => px += len.value,
            LengthUnit::Mm | LengthUnit::Pt => {}
        }
    }
    (ratio, px)
}

fn dimensions_for_long_edge(ratio: f64, long_edge: u32) -> (u32, u32) {
    let long = long_edge.max(1) as f64;
    if ratio >= 1.0 {
        (long_edge.max(1), (long / ratio).round().max(1.0) as u32)
    } else {
        ((long * ratio).round().max(1.0) as u32, long_edge.max(1))
    }
}

fn mm_to_px_u32(mm: f64, dpi: f64) -> u32 {
    (mm * dpi / 25.4).round().max(1.0) as u32
}

fn resolve_padding_px(
    padding: &PaddingConfig,
    canvas_width: u32,
    canvas_height: u32,
    dpi: Option<f64>,
) -> PaddingPx {
    let short_edge = canvas_width.min(canvas_height) as f64;
    let to_u32 = |len: &Length| -> u32 {
        len.to_px(short_edge, dpi)
            .unwrap_or(0.0)
            .max(0.0)
            .round() as u32
    };
    PaddingPx {
        top: to_u32(&padding.top),
        right: to_u32(&padding.right),
        bottom: to_u32(&padding.bottom),
        left: to_u32(&padding.left),
    }
}

fn inner_area(
    canvas_width: u32,
    canvas_height: u32,
    pad: &PaddingPx,
) -> Result<(u32, u32), GeometryError> {
    let used_w = pad.left.saturating_add(pad.right);
    let used_h = pad.top.saturating_add(pad.bottom);
    if used_w >= canvas_width || used_h >= canvas_height {
        return Err(GeometryError::InsufficientInnerArea {
            canvas_width,
            canvas_height,
        });
    }
    Ok((canvas_width - used_w, canvas_height - used_h))
}

fn fit_photo_in_inner(
    source_width: u32,
    source_height: u32,
    inner_w: u32,
    inner_h: u32,
    inner_x: u32,
    inner_y: u32,
    allow_upscale: bool,
) -> Rect {
    let scale_x = inner_w as f64 / source_width as f64;
    let scale_y = inner_h as f64 / source_height as f64;
    let mut scale = scale_x.min(scale_y);
    if !allow_upscale && scale > 1.0 {
        scale = 1.0;
    }

    let photo_w = ((source_width as f64 * scale).round().max(1.0) as u32).min(inner_w);
    let photo_h = ((source_height as f64 * scale).round().max(1.0) as u32).min(inner_h);
    let x = inner_x as i32 + ((inner_w - photo_w) / 2) as i32;
    let y = inner_y as i32 + ((inner_h - photo_h) / 2) as i32;

    Rect {
        x,
        y,
        width: photo_w,
        height: photo_h,
    }
}

fn build_layout(
    canvas_width: u32,
    canvas_height: u32,
    photo_rect: Rect,
    pad: &PaddingPx,
    target_dpi: Option<f64>,
    effective_dpi: Option<f64>,
    warnings: Vec<LayoutWarning>,
) -> ResolvedLayout {
    let middle_h = canvas_height.saturating_sub(pad.top + pad.bottom);
    ResolvedLayout {
        canvas_width,
        canvas_height,
        photo_rect,
        top_bar: Rect {
            x: 0,
            y: 0,
            width: canvas_width,
            height: pad.top,
        },
        right_bar: Rect {
            x: canvas_width.saturating_sub(pad.right) as i32,
            y: pad.top as i32,
            width: pad.right,
            height: middle_h,
        },
        bottom_bar: Rect {
            x: 0,
            y: canvas_height.saturating_sub(pad.bottom) as i32,
            width: canvas_width,
            height: pad.bottom,
        },
        left_bar: Rect {
            x: 0,
            y: pad.top as i32,
            width: pad.left,
            height: middle_h,
        },
        target_dpi,
        effective_dpi,
        warnings,
    }
}
