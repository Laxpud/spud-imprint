use std::borrow::Cow;
use std::collections::{BTreeMap, BTreeSet, HashMap};
use std::fs;
use std::path::{Path, PathBuf};
use std::sync::{Mutex, OnceLock};

use cosmic_text::{
    Align, Attrs, Buffer, Color as CosmicColor, Family, FontSystem, Metrics, Shaping, SwashCache,
    SwashContent, Weight, Wrap,
};
use image::{Rgba, RgbaImage};
use resvg::tiny_skia::{Pixmap as ResvgPixmap, Transform as ResvgTransform};
use resvg::usvg::{Options as UsvgOptions, Tree as UsvgTree};
use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::geometry::{LayoutWarning, Rect, ResolvedLayout, WarningCode};
use crate::imaging::{composite_source_over, draw_rounded_rect_rgba, fast_gaussian_blur_rgba};
use crate::metadata::PhotoMetadata;
use crate::schema::{
    Anchor, Color, DividerElement, DividerOrientation, ElementConfig, LayoutZone, Length,
    LogoElement, LogoFallback, MissingFieldPolicy, StyleBody, TextAlign, TextContrastMode,
    TextElement,
};

#[derive(Debug, Error)]
pub enum ElementsError {
    #[error("invalid color: {0}")]
    Color(String),
    #[error("failed to load font '{path}': {message}")]
    FontLoad { path: String, message: String },
    #[error("logo not found for source '{logo_source}'")]
    LogoNotFound { logo_source: String },
    #[error("failed to parse SVG logo '{path}': {message}")]
    SvgParse { path: String, message: String },
    #[error("failed to allocate element surface ({width}x{height})")]
    SurfaceAllocation { width: u32, height: u32 },
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct InterpolatedTemplate {
    pub text: String,
    pub missing_fields: Vec<String>,
}

/// Pixel bounding box of a rendered overlay element along with its layout zone.
#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
pub struct RenderedElementBox {
    pub index: usize,
    pub id: Option<String>,
    pub kind: String,
    pub zone: LayoutZone,
    pub rect: Rect,
    pub zone_rect: Rect,
}

/// Interpolate EXIF and `{custom.<key>}` placeholders inside a text template.
/// With `MissingFieldPolicy::Omit`, missing fields and adjacent dangling labels/separators are removed.
pub fn interpolate_template(
    template: &str,
    metadata: &PhotoMetadata,
    custom_vars: &BTreeMap<String, String>,
    policy: MissingFieldPolicy,
    placeholder: &str,
) -> InterpolatedTemplate {
    let mut missing_fields = Vec::new();
    let mut out_lines = Vec::new();

    for raw_line in template.split('\n') {
        let mut rendered = String::with_capacity(raw_line.len());
        let mut had_missing = false;
        let mut cursor = 0usize;

        while let Some(rel_open) = raw_line[cursor..].find('{') {
            let open = cursor + rel_open;
            rendered.push_str(&raw_line[cursor..open]);
            let Some(rel_close) = raw_line[open + 1..].find('}') else {
                rendered.push_str(&raw_line[open..]);
                cursor = raw_line.len();
                break;
            };
            let close = open + 1 + rel_close;
            let key = raw_line[open + 1..close].trim();
            cursor = close + 1;

            if let Some(value) = lookup_field(key, metadata, custom_vars) {
                rendered.push_str(&value);
            } else {
                missing_fields.push(normalize_missing_key(key));
                had_missing = true;
                match policy {
                    MissingFieldPolicy::Omit => {
                        strip_dangling_prefix(&mut rendered, key);
                    }
                    MissingFieldPolicy::Placeholder => {
                        rendered.push_str(placeholder);
                    }
                }
            }
        }
        rendered.push_str(&raw_line[cursor..]);

        let final_line = if policy == MissingFieldPolicy::Omit && had_missing {
            clean_omitted_line(&rendered)
        } else {
            rendered.trim_end().to_string()
        };

        if policy == MissingFieldPolicy::Omit {
            if !final_line.is_empty() {
                out_lines.push(final_line);
            }
        } else {
            out_lines.push(final_line);
        }
    }

    missing_fields.dedup();
    InterpolatedTemplate {
        text: out_lines.join("\n"),
        missing_fields,
    }
}

struct CachedFontSystem {
    font_system: FontSystem,
    loaded_files: HashMap<PathBuf, Option<String>>,
}

fn cached_font_system() -> &'static Mutex<CachedFontSystem> {
    static FONT_CACHE: OnceLock<Mutex<CachedFontSystem>> = OnceLock::new();
    FONT_CACHE.get_or_init(|| {
        Mutex::new(CachedFontSystem {
            font_system: FontSystem::new(),
            loaded_files: HashMap::new(),
        })
    })
}

/// Enumerate unique, sorted font family names available on the current system.
pub fn list_system_font_families() -> Vec<String> {
    let guard = cached_font_system()
        .lock()
        .unwrap_or_else(|e| e.into_inner());
    let mut families = BTreeSet::new();
    for face in guard.font_system.db().faces() {
        for (name, _) in &face.families {
            let trimmed = name.trim();
            if !trimmed.is_empty() {
                families.insert(trimmed.to_string());
            }
        }
    }
    families.into_iter().collect()
}

/// Render all configured `[[elements]]` (text, SVG logo, divider) directly onto the canvas.
pub fn render_elements_rgba(
    canvas: &mut RgbaImage,
    style: &StyleBody,
    layout: &ResolvedLayout,
    metadata: &PhotoMetadata,
    custom_vars: &BTreeMap<String, String>,
    logo_search_dirs: &[PathBuf],
) -> Result<Vec<LayoutWarning>, ElementsError> {
    let (warnings, _) = render_elements_rgba_with_bounds(
        canvas,
        style,
        layout,
        metadata,
        custom_vars,
        logo_search_dirs,
    )?;
    Ok(warnings)
}

/// Render all configured `[[elements]]` and return both warnings and rendered pixel bounds.
pub fn render_elements_rgba_with_bounds(
    canvas: &mut RgbaImage,
    style: &StyleBody,
    layout: &ResolvedLayout,
    metadata: &PhotoMetadata,
    custom_vars: &BTreeMap<String, String>,
    logo_search_dirs: &[PathBuf],
) -> Result<(Vec<LayoutWarning>, Vec<RenderedElementBox>), ElementsError> {
    if style.elements.is_empty() {
        return Ok((Vec::new(), Vec::new()));
    }

    let short_edge = layout.canvas_width.min(layout.canvas_height) as f64;
    let dpi = layout.target_dpi;
    let mut warnings = Vec::new();
    let mut boxes = Vec::new();
    let mut font_guard: Option<std::sync::MutexGuard<'_, CachedFontSystem>> = None;
    let mut swash_cache = SwashCache::new();

    for (index, element) in style.elements.iter().enumerate() {
        match element {
            ElementConfig::Text(el) => {
                let guard = font_guard.get_or_insert_with(|| {
                    cached_font_system()
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                });
                let cache = &mut **guard;
                let (w, rect) = render_text_element(
                    canvas,
                    el,
                    layout,
                    metadata,
                    custom_vars,
                    short_edge,
                    dpi,
                    &mut cache.font_system,
                    &mut cache.loaded_files,
                    &mut swash_cache,
                )?;
                warnings.extend(w);
                if let Some(rect) = rect {
                    boxes.push(RenderedElementBox {
                        index,
                        id: el.id.clone(),
                        kind: "text".to_string(),
                        zone: el.zone,
                        rect,
                        zone_rect: zone_rect_for(layout, el.zone),
                    });
                }
            }
            ElementConfig::Logo(el) => {
                let (w, rect) = render_logo_element(
                    canvas,
                    el,
                    layout,
                    metadata,
                    short_edge,
                    dpi,
                    logo_search_dirs,
                )?;
                warnings.extend(w);
                if let Some(rect) = rect {
                    boxes.push(RenderedElementBox {
                        index,
                        id: el.id.clone(),
                        kind: "logo".to_string(),
                        zone: el.zone,
                        rect,
                        zone_rect: zone_rect_for(layout, el.zone),
                    });
                }
            }
            ElementConfig::Divider(el) => {
                let rect = render_divider_element(canvas, el, layout, short_edge, dpi)?;
                boxes.push(RenderedElementBox {
                    index,
                    id: el.id.clone(),
                    kind: "divider".to_string(),
                    zone: el.zone,
                    rect,
                    zone_rect: zone_rect_for(layout, el.zone),
                });
            }
        }
    }

    Ok((warnings, boxes))
}

#[allow(clippy::too_many_arguments)]
fn render_text_element(
    canvas: &mut RgbaImage,
    el: &TextElement,
    layout: &ResolvedLayout,
    metadata: &PhotoMetadata,
    custom_vars: &BTreeMap<String, String>,
    short_edge: f64,
    dpi: Option<f64>,
    font_system: &mut FontSystem,
    loaded_files: &mut HashMap<PathBuf, Option<String>>,
    swash_cache: &mut SwashCache,
) -> Result<(Vec<LayoutWarning>, Option<Rect>), ElementsError> {
    let mut warnings = Vec::new();
    let interpolated = interpolate_template(
        &el.template,
        metadata,
        custom_vars,
        el.missing_field_policy,
        &el.placeholder,
    );

    if !interpolated.missing_fields.is_empty() {
        let joined = interpolated.missing_fields.join(", ");
        warnings.push(LayoutWarning {
            code: WarningCode::MissingExifFields {
                element_id: el.id.clone(),
                fields: interpolated.missing_fields,
            },
            message: format!("missing template field(s): {joined}"),
        });
    }

    if interpolated.text.trim().is_empty() {
        return Ok((warnings, None));
    }

    let font_size_px = length_to_px(&el.font_size, short_edge, dpi).max(1.0) as f32;
    let line_height_px = (font_size_px * el.line_height as f32).max(1.0);
    let letter_spacing_px = length_to_px(&el.letter_spacing, short_edge, dpi) as f32;
    let color = parse_color(&el.color)?;

    let loaded_family_name = resolve_font_family(font_system, loaded_files, &el.font_family)?;
    let lower_family = el.font_family.to_ascii_lowercase();
    let family = match loaded_family_name.as_deref() {
        Some(name) => Family::Name(name),
        None => match lower_family.as_str() {
            "sans-serif" | "sans" => Family::SansSerif,
            "serif" => Family::Serif,
            "monospace" | "mono" => Family::Monospace,
            _ => Family::Name(el.font_family.as_str()),
        },
    };

    let attrs = Attrs::new()
        .family(family)
        .weight(Weight(el.font_weight))
        .color(CosmicColor::rgba(color.r, color.g, color.b, color.a));

    let attrs = if letter_spacing_px.abs() > 0.01 {
        attrs.letter_spacing(letter_spacing_px / font_size_px)
    } else {
        attrs
    };

    let align = match el.align {
        TextAlign::Left => Align::Left,
        TextAlign::Center => Align::Center,
        TextAlign::Right => Align::Right,
    };

    let mut buffer = Buffer::new(font_system, Metrics::new(font_size_px, line_height_px));
    let max_width = (layout.canvas_width as f32).max(font_size_px * 4.0);
    buffer.set_wrap(Wrap::None);
    buffer.set_size(Some(max_width), None);
    buffer.set_text(&interpolated.text, &attrs, Shaping::Advanced, Some(align));
    buffer.shape_until_scroll(font_system, false);

    // Measure actual line widths to size a tight surface so right/center alignment stays exact.
    let mut content_w = 0.0f32;
    let mut line_count = 0usize;
    for run in buffer.layout_runs() {
        content_w = content_w.max(run.line_w);
        line_count += 1;
    }
    if content_w <= 0.5 || line_count == 0 {
        return Ok((warnings, None));
    }

    let pad_x = (font_size_px * 0.15).ceil() as i32;
    let pad_y = (font_size_px * 0.15).ceil() as i32;
    let surf_w = (content_w.ceil() as i32 + pad_x * 2).max(1) as u32;
    let surf_h = ((line_count as f32 * line_height_px).ceil() as i32 + pad_y * 2).max(1) as u32;

    let zone_rect = zone_rect_for(layout, el.zone);
    let off_x = length_to_px(&el.offset.x, short_edge, dpi).round() as i32;
    let off_y = length_to_px(&el.offset.y, short_edge, dpi).round() as i32;
    let (origin_x, origin_y) =
        compute_anchor_origin(zone_rect, el.anchor, surf_w, surf_h, off_x, off_y);

    let contrast_mode = el.effective_contrast_mode();
    let base_shadow = match &el.shadow {
        Some(shadow) => Some(parse_color(&shadow.color)?),
        None => None,
    };
    let (eff_color, eff_shadow_color) = if contrast_mode == TextContrastMode::Block {
        resolve_effective_text_colors(
            canvas,
            origin_x,
            origin_y,
            surf_w,
            surf_h,
            color,
            base_shadow,
            true,
        )
    } else {
        (color, base_shadow)
    };
    let eff_attrs = attrs.color(CosmicColor::rgba(
        eff_color.r,
        eff_color.g,
        eff_color.b,
        eff_color.a,
    ));

    // Re-shape inside the tight buffer width so multi-line alignment matches the text block box.
    buffer.set_size(Some(content_w.ceil().max(1.0)), Some(surf_h as f32));
    buffer.set_text(&interpolated.text, &eff_attrs, Shaping::Advanced, Some(align));
    buffer.shape_until_scroll(font_system, false);

    // Sample per-glyph background luminance BEFORE drawing backdrop/shadow so glyphs track the photo.
    let glyph_tints = if contrast_mode == TextContrastMode::PerChar {
        build_per_char_glyph_tints(canvas, &buffer, origin_x, origin_y, pad_x, pad_y, color.a)
    } else {
        Vec::new()
    };

    let mut text_surface = RgbaImage::new(surf_w, surf_h);
    buffer.draw(
        font_system,
        swash_cache,
        CosmicColor::rgba(eff_color.r, eff_color.g, eff_color.b, eff_color.a),
        |x, y, w, h, glyph_color| {
            let _ = (w, h);
            let dx = x + pad_x;
            let dy = y + pad_y;
            if dx < 0 || dy < 0 || dx >= surf_w as i32 || dy >= surf_h as i32 {
                return;
            }
            let sa = glyph_color.a() as f32 / 255.0;
            if sa <= 0.0 {
                return;
            }
            let dp = text_surface.get_pixel_mut(dx as u32, dy as u32);
            let da = dp[3] as f32 / 255.0;
            let out_a = sa + da * (1.0 - sa);
            if out_a <= 0.0 {
                return;
            }
            let src_rgb = if let Some(rgb) = lookup_glyph_tint(&glyph_tints, x, y) {
                rgb
            } else {
                [glyph_color.r(), glyph_color.g(), glyph_color.b()]
            };
            for c in 0..3 {
                let blended = (src_rgb[c] as f32 * sa + dp[c] as f32 * da * (1.0 - sa)) / out_a;
                dp[c] = blended.round().clamp(0.0, 255.0) as u8;
            }
            dp[3] = (out_a * 255.0).round().clamp(0.0, 255.0) as u8;
        },
    );

    // If a custom rasterized color glyph was requested directly via swash cache, ensure unused warning stays clean.
    let _ = SwashContent::Mask;

    // 1. Feathered dark scrim backdrop behind everything.
    if let Some(backdrop) = &el.backdrop {
        let bc = parse_color(&backdrop.color)?;
        if bc.a > 0 {
            let bx_pad = length_to_px(&backdrop.padding_x, short_edge, dpi).round().max(0.0) as u32;
            let by_pad = length_to_px(&backdrop.padding_y, short_edge, dpi).round().max(0.0) as u32;
            let blur_px = length_to_px(&backdrop.blur_radius, short_edge, dpi).max(0.0) as f32;
            let blur_margin = (blur_px * 2.5).ceil() as u32 + 2;
            let cap_w = surf_w.saturating_add(bx_pad * 2);
            let cap_h = surf_h.saturating_add(by_pad * 2);
            let layer_w = cap_w.saturating_add(blur_margin * 2);
            let layer_h = cap_h.saturating_add(blur_margin * 2);
            let radius = cap_h as f32 / 2.0;

            if let Ok(mut scrim) = draw_rounded_rect_rgba(
                layer_w,
                layer_h,
                blur_margin as f32,
                blur_margin as f32,
                cap_w as f32,
                cap_h as f32,
                radius,
                [bc.r, bc.g, bc.b, bc.a],
            ) {
                if blur_px > 0.25 {
                    scrim = fast_gaussian_blur_rgba(&scrim, blur_px);
                }
                let bx = origin_x - bx_pad as i32 - blur_margin as i32;
                let by = origin_y - by_pad as i32 - blur_margin as i32;
                composite_source_over(canvas, &scrim, bx, by, 1.0);
            }
        }
    }

    // 2. Drop shadow layer.
    if let (Some(shadow), Some(sc)) = (&el.shadow, eff_shadow_color) {
        let s_off_x = length_to_px(&shadow.offset_x, short_edge, dpi).round() as i32;
        let s_off_y = length_to_px(&shadow.offset_y, short_edge, dpi).round() as i32;
        let blur_px = length_to_px(&shadow.blur_radius, short_edge, dpi) as f32;
        let pad = (blur_px * 3.0).ceil() as u32 + 2;

        let mut shadow_surface = RgbaImage::new(surf_w + pad * 2, surf_h + pad * 2);
        for (px, py, pixel) in text_surface.enumerate_pixels() {
            if pixel[3] == 0 {
                continue;
            }
            let a = ((pixel[3] as u16 * sc.a as u16 + 127) / 255) as u8;
            shadow_surface.put_pixel(px + pad, py + pad, Rgba([sc.r, sc.g, sc.b, a]));
        }
        if blur_px > 0.25 {
            shadow_surface = fast_gaussian_blur_rgba(&shadow_surface, blur_px);
        }
        composite_source_over(
            canvas,
            &shadow_surface,
            origin_x + s_off_x - pad as i32,
            origin_y + s_off_y - pad as i32,
            1.0,
        );
    }

    // 3. Subtle circular-dilated outline stroke or feathered glyph-contour halo.
    if let Some(stroke) = &el.stroke {
        let sc = parse_color(&stroke.color)?;
        let radius_f = length_to_px(&stroke.width, short_edge, dpi).max(0.0) as f32;
        let blur_px = length_to_px(&stroke.blur_radius, short_edge, dpi).max(0.0) as f32;
        if sc.a > 0 && (radius_f >= 0.35 || blur_px > 0.25) {
            let (stroke_surface, pad) = if radius_f >= 0.35 {
                build_stroke_surface(&text_surface, radius_f, sc)
            } else {
                let mut tinted = RgbaImage::new(surf_w, surf_h);
                for (px, py, pixel) in text_surface.enumerate_pixels() {
                    if pixel[3] == 0 {
                        continue;
                    }
                    let a = ((pixel[3] as u16 * sc.a as u16 + 127) / 255) as u8;
                    tinted.put_pixel(px, py, Rgba([sc.r, sc.g, sc.b, a]));
                }
                (tinted, 0)
            };

            if blur_px > 0.25 {
                let blur_pad = (blur_px * 2.5).ceil() as u32 + 2;
                let mut padded = RgbaImage::new(
                    stroke_surface.width().saturating_add(blur_pad * 2),
                    stroke_surface.height().saturating_add(blur_pad * 2),
                );
                composite_source_over(&mut padded, &stroke_surface, blur_pad as i32, blur_pad as i32, 1.0);
                let blurred = fast_gaussian_blur_rgba(&padded, blur_px);
                let total_pad = pad.saturating_add(blur_pad) as i32;
                composite_source_over(
                    canvas,
                    &blurred,
                    origin_x - total_pad,
                    origin_y - total_pad,
                    1.0,
                );
            } else {
                composite_source_over(
                    canvas,
                    &stroke_surface,
                    origin_x - pad as i32,
                    origin_y - pad as i32,
                    1.0,
                );
            }
        }
    }

    composite_source_over(canvas, &text_surface, origin_x, origin_y, 1.0);
    Ok((
        warnings,
        Some(Rect {
            x: origin_x,
            y: origin_y,
            width: surf_w,
            height: surf_h,
        }),
    ))
}

fn render_logo_element(
    canvas: &mut RgbaImage,
    el: &LogoElement,
    layout: &ResolvedLayout,
    metadata: &PhotoMetadata,
    short_edge: f64,
    dpi: Option<f64>,
    logo_search_dirs: &[PathBuf],
) -> Result<(Vec<LayoutWarning>, Option<Rect>), ElementsError> {
    let mut warnings = Vec::new();
    let logo_path = find_logo_path(&el.source, metadata, logo_search_dirs);
    let Some(path) = logo_path else {
        match el.fallback {
            LogoFallback::Omit => {
                warnings.push(LayoutWarning {
                    code: WarningCode::LogoNotFound {
                        element_id: el.id.clone(),
                        source: el.source.clone(),
                    },
                    message: format!("logo SVG not found for source '{}'", el.source),
                });
                return Ok((warnings, None));
            }
            LogoFallback::Error => {
                return Err(ElementsError::LogoNotFound {
                    logo_source: el.source.clone(),
                });
            }
        }
    };

    let svg_bytes = fs::read(&path).map_err(|e| ElementsError::SvgParse {
        path: path.display().to_string(),
        message: e.to_string(),
    })?;
    let options = UsvgOptions::default();
    let resolvers = resvg::usvg::Resolvers::default();
    let tree = UsvgTree::from_data(&svg_bytes, &options, &resolvers).map_err(|e| {
        ElementsError::SvgParse {
            path: path.display().to_string(),
            message: e.to_string(),
        }
    })?;

    let svg_size = tree.size();
    let target_h = length_to_px(&el.height, short_edge, dpi).round().max(1.0) as u32;
    let scale = if svg_size.height() > 0.0 {
        target_h as f32 / svg_size.height()
    } else {
        1.0
    };
    let target_w = (svg_size.width() * scale).round().max(1.0) as u32;

    let mut pixmap = ResvgPixmap::new(target_w, target_h).ok_or(
        ElementsError::SurfaceAllocation {
            width: target_w,
            height: target_h,
        },
    )?;
    let transform = ResvgTransform::from_scale(scale, scale);
    resvg::render(&tree, transform, &mut pixmap.as_mut());

    let tint = match &el.tint {
        Some(c) => Some(parse_color(c)?),
        None => None,
    };

    let mut out = vec![0u8; (target_w * target_h * 4) as usize];
    for (src, dst) in pixmap
        .data()
        .as_chunks::<4>()
        .0
        .iter()
        .zip(out.as_chunks_mut::<4>().0.iter_mut())
    {
        let a = src[3];
        if a == 0 {
            continue;
        }
        if let Some(t) = tint {
            let scaled_a = ((a as u16 * t.a as u16 + 127) / 255) as u8;
            dst[0] = t.r;
            dst[1] = t.g;
            dst[2] = t.b;
            dst[3] = scaled_a;
        } else {
            let af = 255.0 / a as f32;
            dst[0] = (src[0] as f32 * af).round().clamp(0.0, 255.0) as u8;
            dst[1] = (src[1] as f32 * af).round().clamp(0.0, 255.0) as u8;
            dst[2] = (src[2] as f32 * af).round().clamp(0.0, 255.0) as u8;
            dst[3] = a;
        }
    }

    let logo_img = RgbaImage::from_raw(target_w, target_h, out).ok_or(
        ElementsError::SurfaceAllocation {
            width: target_w,
            height: target_h,
        },
    )?;

    let zone_rect = zone_rect_for(layout, el.zone);
    let off_x = length_to_px(&el.offset.x, short_edge, dpi).round() as i32;
    let off_y = length_to_px(&el.offset.y, short_edge, dpi).round() as i32;
    let (origin_x, origin_y) =
        compute_anchor_origin(zone_rect, el.anchor, target_w, target_h, off_x, off_y);
    composite_source_over(canvas, &logo_img, origin_x, origin_y, 1.0);
    Ok((
        warnings,
        Some(Rect {
            x: origin_x,
            y: origin_y,
            width: target_w,
            height: target_h,
        }),
    ))
}

fn render_divider_element(
    canvas: &mut RgbaImage,
    el: &DividerElement,
    layout: &ResolvedLayout,
    short_edge: f64,
    dpi: Option<f64>,
) -> Result<Rect, ElementsError> {
    let color = parse_color(&el.color)?;
    let len_px = length_to_px(&el.length, short_edge, dpi).round().max(1.0) as u32;
    let thick_px = length_to_px(&el.thickness, short_edge, dpi).round().max(1.0) as u32;
    let (w, h) = match el.orientation {
        DividerOrientation::Vertical => (thick_px, len_px),
        DividerOrientation::Horizontal => (len_px, thick_px),
    };

    let divider = RgbaImage::from_pixel(w, h, Rgba([color.r, color.g, color.b, color.a]));
    let zone_rect = zone_rect_for(layout, el.zone);
    let off_x = length_to_px(&el.offset.x, short_edge, dpi).round() as i32;
    let off_y = length_to_px(&el.offset.y, short_edge, dpi).round() as i32;
    let (origin_x, origin_y) = compute_anchor_origin(zone_rect, el.anchor, w, h, off_x, off_y);
    composite_source_over(canvas, &divider, origin_x, origin_y, 1.0);
    Ok(Rect {
        x: origin_x,
        y: origin_y,
        width: w,
        height: h,
    })
}

fn resolve_font_family(
    font_system: &mut FontSystem,
    loaded_files: &mut HashMap<PathBuf, Option<String>>,
    font_family: &str,
) -> Result<Option<String>, ElementsError> {
    let Some(path) = locate_font_file(font_family) else {
        return Ok(None);
    };
    let canonical = fs::canonicalize(&path).unwrap_or_else(|_| path.clone());
    if let Some(cached) = loaded_files.get(&canonical) {
        return Ok(cached.clone());
    }

    let before_count = font_system.db().faces().count();
    font_system
        .db_mut()
        .load_font_file(&canonical)
        .map_err(|e| ElementsError::FontLoad {
            path: canonical.display().to_string(),
            message: e.to_string(),
        })?;
    let name = font_system
        .db()
        .faces()
        .nth(before_count)
        .or_else(|| font_system.db().faces().last())
        .and_then(|face| face.families.first())
        .map(|(name, _)| name.clone());
    loaded_files.insert(canonical, name.clone());
    Ok(name)
}

fn locate_font_file(font_family: &str) -> Option<PathBuf> {
    let direct = Path::new(font_family);
    if direct.is_file() {
        return Some(direct.to_path_buf());
    }
    if !direct.is_relative() {
        return None;
    }

    if let Ok(cwd) = std::env::current_dir() {
        for ancestor in cwd.ancestors().take(6) {
            let candidate = ancestor.join(direct);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
    }

    if let Ok(exe) = std::env::current_exe() {
        if let Some(parent) = exe.parent() {
            for ancestor in parent.ancestors().take(8) {
                let candidate = ancestor.join(direct);
                if candidate.is_file() {
                    return Some(candidate);
                }
            }
        }
    }

    let workspace_candidate = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../..")
        .join(direct);
    if workspace_candidate.is_file() {
        return Some(workspace_candidate);
    }

    None
}

fn find_logo_path(
    source: &str,
    metadata: &PhotoMetadata,
    search_dirs: &[PathBuf],
) -> Option<PathBuf> {
    if source == "auto_exif_make" {
        let make = metadata.make.as_deref()?;
        let brand = normalize_brand_slug(make);
        if brand.is_empty() {
            return None;
        }
        let filename = format!("{brand}.svg");
        for dir in search_dirs {
            let candidate = dir.join(&filename);
            if candidate.is_file() {
                return Some(candidate);
            }
        }
        let default_candidate = Path::new("assets/logos").join(&filename);
        if default_candidate.is_file() {
            return Some(default_candidate);
        }
        return None;
    }

    let direct = Path::new(source);
    if direct.is_file() {
        return Some(direct.to_path_buf());
    }
    let with_ext = if direct.extension().is_none() {
        format!("{source}.svg")
    } else {
        source.to_string()
    };
    for dir in search_dirs {
        let candidate = dir.join(&with_ext);
        if candidate.is_file() {
            return Some(candidate);
        }
    }
    let default_candidate = Path::new("assets/logos").join(&with_ext);
    if default_candidate.is_file() {
        return Some(default_candidate);
    }
    None
}

fn normalize_brand_slug(make: &str) -> String {
    let lower = make.to_ascii_lowercase();
    for (needle, slug) in [
        ("hasselblad", "hasselblad"),
        ("fujifilm", "fujifilm"),
        ("fuji", "fujifilm"),
        ("panasonic", "panasonic"),
        ("lumix", "panasonic"),
        ("olympus", "olympus"),
        ("om digital", "om-system"),
        ("canon", "canon"),
        ("nikon", "nikon"),
        ("sony", "sony"),
        ("leica", "leica"),
        ("ricoh", "ricoh"),
        ("pentax", "pentax"),
        ("sigma", "sigma"),
        ("apple", "apple"),
        ("huawei", "huawei"),
        ("xiaomi", "xiaomi"),
        ("dji", "dji"),
    ] {
        if lower.contains(needle) {
            return slug.to_string();
        }
    }
    lower
        .chars()
        .filter(|c| c.is_ascii_alphanumeric() || *c == '-' || *c == '_')
        .collect()
}

fn zone_rect_for(layout: &ResolvedLayout, zone: LayoutZone) -> Rect {
    match zone {
        LayoutZone::BottomBar => layout.bottom_bar,
        LayoutZone::TopBar => layout.top_bar,
        LayoutZone::LeftBar => layout.left_bar,
        LayoutZone::RightBar => layout.right_bar,
        LayoutZone::Canvas => Rect {
            x: 0,
            y: 0,
            width: layout.canvas_width,
            height: layout.canvas_height,
        },
        LayoutZone::Photo => layout.photo_rect,
    }
}

fn compute_anchor_origin(
    zone: Rect,
    anchor: Anchor,
    elem_w: u32,
    elem_h: u32,
    offset_x: i32,
    offset_y: i32,
) -> (i32, i32) {
    let zw = zone.width as i32;
    let zh = zone.height as i32;
    let ew = elem_w as i32;
    let eh = elem_h as i32;

    let x = match anchor {
        Anchor::TopLeft | Anchor::CenterLeft | Anchor::BottomLeft => zone.x,
        Anchor::TopCenter | Anchor::Center | Anchor::BottomCenter => zone.x + (zw - ew) / 2,
        Anchor::TopRight | Anchor::CenterRight | Anchor::BottomRight => zone.x + zw - ew,
    };
    let y = match anchor {
        Anchor::TopLeft | Anchor::TopCenter | Anchor::TopRight => zone.y,
        Anchor::CenterLeft | Anchor::Center | Anchor::CenterRight => zone.y + (zh - eh) / 2,
        Anchor::BottomLeft | Anchor::BottomCenter | Anchor::BottomRight => zone.y + zh - eh,
    };
    (x + offset_x, y + offset_y)
}

fn normalize_missing_key(key: &str) -> String {
    if key.starts_with("date:") {
        "date".to_string()
    } else if key.starts_with("datetime:") {
        "datetime".to_string()
    } else {
        key.to_string()
    }
}

fn lookup_field<'a>(
    key: &str,
    metadata: &'a PhotoMetadata,
    custom_vars: &'a BTreeMap<String, String>,
) -> Option<Cow<'a, str>> {
    if let Some(custom_key) = key.strip_prefix("custom.") {
        return custom_vars
            .get(custom_key)
            .map(String::as_str)
            .filter(|s| !s.is_empty())
            .map(Cow::Borrowed);
    }
    if let Some(fmt) = key.strip_prefix("date:") {
        return format_exif_date(metadata.date.as_deref(), metadata.datetime.as_deref(), fmt)
            .map(Cow::Owned);
    }
    if let Some(fmt) = key.strip_prefix("datetime:") {
        let raw_dt = metadata.datetime.as_deref()?;
        return format_exif_date(None, Some(raw_dt), fmt).map(Cow::Owned);
    }
    match key {
        "make" => metadata.make.as_deref().map(Cow::Borrowed),
        "model" => metadata.model.as_deref().map(Cow::Borrowed),
        "lens" => metadata.lens.as_deref().map(Cow::Borrowed),
        "focal_length" => metadata.focal_length.as_deref().map(Cow::Borrowed),
        "focal_length_35mm" => metadata.focal_length_35mm.as_deref().map(Cow::Borrowed),
        "aperture" => metadata.aperture.as_deref().map(Cow::Borrowed),
        "shutter_speed" => metadata.shutter_speed.as_deref().map(Cow::Borrowed),
        "iso" => metadata.iso.as_deref().map(Cow::Borrowed),
        "date" => metadata.date.as_deref().map(Cow::Borrowed),
        "datetime" => metadata.datetime.as_deref().map(Cow::Borrowed),
        _ => None,
    }
}

struct ParsedDateTime {
    year: u32,
    month: u32,
    day: u32,
    hour: u32,
    minute: u32,
    second: u32,
}

fn parse_exif_datetime(date: Option<&str>, datetime: Option<&str>) -> Option<ParsedDateTime> {
    let mut year = None;
    let mut month = None;
    let mut day = None;
    let mut hour = 0u32;
    let mut minute = 0u32;
    let mut second = 0u32;

    if let Some(dt_raw) = datetime {
        let mut parts = dt_raw.split_whitespace();
        if let Some(d_part) = parts.next() {
            if let Some((y, m, d)) = parse_date_triple(d_part) {
                year = Some(y);
                month = Some(m);
                day = Some(d);
            }
        }
        if let Some(t_part) = parts.next() {
            let mut tp = t_part.split(':');
            if let (Some(h), Some(mi), Some(s)) = (tp.next(), tp.next(), tp.next()) {
                if let (Ok(hv), Ok(mv), Ok(sv)) = (
                    h.parse::<u32>(),
                    mi.parse::<u32>(),
                    s.chars().take(2).collect::<String>().parse::<u32>(),
                ) {
                    if hv <= 23 && mv <= 59 && sv <= 59 {
                        hour = hv;
                        minute = mv;
                        second = sv;
                    }
                }
            }
        }
    }

    if let Some(d_raw) = date {
        if let Some((y, m, d)) = parse_date_triple(d_raw.trim()) {
            year = Some(y);
            month = Some(m);
            day = Some(d);
        }
    }

    Some(ParsedDateTime {
        year: year?,
        month: month?,
        day: day?,
        hour,
        minute,
        second,
    })
}

fn parse_date_triple(raw: &str) -> Option<(u32, u32, u32)> {
    let mut parts = if raw.contains('-') {
        raw.split('-')
    } else if raw.contains(':') {
        raw.split(':')
    } else {
        return None;
    };
    let y: u32 = parts.next()?.parse().ok()?;
    let m: u32 = parts.next()?.parse().ok()?;
    let d: u32 = parts.next()?.parse().ok()?;
    if !(1..=12).contains(&m) || !(1..=31).contains(&d) {
        return None;
    }
    Some((y, m, d))
}

fn format_exif_date(date: Option<&str>, datetime: Option<&str>, fmt: &str) -> Option<String> {
    const MONTHS_SHORT: [&str; 12] = [
        "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec",
    ];
    const MONTHS_LONG: [&str; 12] = [
        "January",
        "February",
        "March",
        "April",
        "May",
        "June",
        "July",
        "August",
        "September",
        "October",
        "November",
        "December",
    ];

    let dt = parse_exif_datetime(date, datetime)?;
    let month_idx = (dt.month - 1) as usize;
    let mut out = String::with_capacity(fmt.len() + 8);
    let mut chars = fmt.chars().peekable();

    while let Some(ch) = chars.next() {
        if ch != '%' {
            out.push(ch);
            continue;
        }
        match chars.next() {
            Some('%') => out.push('%'),
            Some('Y') => out.push_str(&format!("{:04}", dt.year)),
            Some('y') => out.push_str(&format!("{:02}", dt.year % 100)),
            Some('m') => out.push_str(&format!("{:02}", dt.month)),
            Some('d') => out.push_str(&format!("{:02}", dt.day)),
            Some('H') => out.push_str(&format!("{:02}", dt.hour)),
            Some('M') => out.push_str(&format!("{:02}", dt.minute)),
            Some('S') => out.push_str(&format!("{:02}", dt.second)),
            Some('b') => out.push_str(MONTHS_SHORT[month_idx]),
            Some('B') => out.push_str(MONTHS_LONG[month_idx]),
            Some('-') => match chars.next() {
                Some('m') => out.push_str(&dt.month.to_string()),
                Some('d') => out.push_str(&dt.day.to_string()),
                Some(other) => {
                    out.push('%');
                    out.push('-');
                    out.push(other);
                }
                None => {
                    out.push('%');
                    out.push('-');
                }
            },
            Some('^') => match chars.next() {
                Some('b') => out.push_str(&MONTHS_SHORT[month_idx].to_ascii_uppercase()),
                Some('B') => out.push_str(&MONTHS_LONG[month_idx].to_ascii_uppercase()),
                Some(other) => {
                    out.push('%');
                    out.push('^');
                    out.push(other);
                }
                None => {
                    out.push('%');
                    out.push('^');
                }
            },
            Some(other) => {
                out.push('%');
                out.push(other);
            }
            None => out.push('%'),
        }
    }

    Some(out)
}

fn strip_dangling_prefix(rendered: &mut String, key: &str) {
    if key == "iso" {
        let trimmed_len = rendered.trim_end().len();
        let prefix = &rendered[..trimmed_len];
        if prefix
            .get(prefix.len().saturating_sub(3)..)
            .is_some_and(|tail| tail.eq_ignore_ascii_case("ISO"))
        {
            let new_len = trimmed_len - 3;
            let before = &rendered[..new_len];
            let at_boundary = before.is_empty()
                || before.ends_with(|c: char| c.is_whitespace() || c == '·' || c == '|' || c == '/');
            if at_boundary {
                rendered.truncate(new_len);
            }
        }
    }
}

fn clean_omitted_line(line: &str) -> String {
    let mut out = String::with_capacity(line.len());
    let mut space_run = 0usize;
    for ch in line.chars() {
        if ch.is_whitespace() {
            space_run += 1;
            if space_run <= 2 && !out.is_empty() {
                out.push(' ');
            }
        } else {
            space_run = 0;
            out.push(ch);
        }
    }

    let is_sep = |c: char| matches!(c, '·' | '|' | '/' | '-' | ' ');
    let trimmed = out.trim_matches(is_sep).to_string();
    // Collapse repeated middle separators left behind by omitted fields (e.g. "·  ·").
    let mut result = trimmed;
    for pair in ["·  ·", "· ·", "|  |", "| |"] {
        while result.contains(pair) {
            result = result.replace(pair, if pair.starts_with('·') { "·" } else { "|" });
        }
    }
    result.trim_matches(is_sep).to_string()
}

fn length_to_px(length: &Length, short_edge: f64, dpi: Option<f64>) -> f64 {
    length.to_px(short_edge, dpi).unwrap_or(0.0)
}

fn parse_color(color: &Color) -> Result<crate::schema::Rgba, ElementsError> {
    color.parse_rgba().map_err(ElementsError::Color)
}

fn relative_luminance(r: u8, g: u8, b: u8) -> f32 {
    (0.2126 * r as f32 + 0.7152 * g as f32 + 0.0722 * b as f32) / 255.0
}

fn sample_region_luminance(canvas: &RgbaImage, x: i32, y: i32, w: u32, h: u32) -> Option<f32> {
    let cw = canvas.width() as i32;
    let ch = canvas.height() as i32;
    let x0 = x.max(0);
    let y0 = y.max(0);
    let x1 = (x + w as i32).min(cw);
    let y1 = (y + h as i32).min(ch);
    if x1 <= x0 || y1 <= y0 {
        return None;
    }

    let area = (x1 - x0) as u64 * (y1 - y0) as u64;
    let step = if area > 4000 { 2 } else { 1 };
    let mut sum = 0.0f64;
    let mut count = 0u64;
    let mut py = y0;
    while py < y1 {
        let mut px = x0;
        while px < x1 {
            let p = canvas.get_pixel(px as u32, py as u32);
            sum += relative_luminance(p[0], p[1], p[2]) as f64;
            count += 1;
            px += step;
        }
        py += step;
    }
    if count == 0 {
        None
    } else {
        Some((sum / count as f64) as f32)
    }
}

#[allow(clippy::too_many_arguments)]
fn resolve_effective_text_colors(
    canvas: &RgbaImage,
    origin_x: i32,
    origin_y: i32,
    surf_w: u32,
    surf_h: u32,
    base_color: crate::schema::Rgba,
    base_shadow: Option<crate::schema::Rgba>,
    auto_contrast: bool,
) -> (crate::schema::Rgba, Option<crate::schema::Rgba>) {
    if !auto_contrast {
        return (base_color, base_shadow);
    }
    let Some(bg_luma) = sample_region_luminance(canvas, origin_x, origin_y, surf_w, surf_h) else {
        return (base_color, base_shadow);
    };
    let text_luma = relative_luminance(base_color.r, base_color.g, base_color.b);
    if bg_luma >= 0.62 && text_luma >= 0.50 {
        let adapted_text = crate::schema::Rgba {
            r: 0x1F,
            g: 0x23,
            b: 0x29,
            a: base_color.a,
        };
        let adapted_shadow = base_shadow.map(|_| crate::schema::Rgba {
            r: 0xFF,
            g: 0xFF,
            b: 0xFF,
            a: 0x73,
        });
        (adapted_text, adapted_shadow)
    } else if bg_luma <= 0.35 && text_luma < 0.50 {
        let adapted_text = crate::schema::Rgba {
            r: 0xFA,
            g: 0xF8,
            b: 0xF5,
            a: base_color.a,
        };
        let adapted_shadow = base_shadow.map(|_| crate::schema::Rgba {
            r: 0x00,
            g: 0x00,
            b: 0x00,
            a: 0x80,
        });
        (adapted_text, adapted_shadow)
    } else {
        (base_color, base_shadow)
    }
}

struct GlyphTint {
    x0: i32,
    y0: i32,
    x1: i32,
    y1: i32,
    rgb: [u8; 3],
}

fn build_per_char_glyph_tints(
    canvas: &RgbaImage,
    buffer: &Buffer,
    origin_x: i32,
    origin_y: i32,
    pad_x: i32,
    pad_y: i32,
    _alpha: u8,
) -> Vec<GlyphTint> {
    let mut tints = Vec::new();
    for run in buffer.layout_runs() {
        let y0 = run.line_top.floor() as i32;
        let y1 = (run.line_top + run.line_height).ceil() as i32;
        let sample_h = (y1 - y0).max(4) as u32;
        for glyph in run.glyphs {
            let x0 = glyph.x.floor() as i32;
            let x1 = (glyph.x + glyph.w).ceil() as i32;
            let sample_w = (x1 - x0).max(4) as u32;
            let cx = origin_x + pad_x + x0;
            let cy = origin_y + pad_y + y0;
            let bg_luma = sample_region_luminance(canvas, cx, cy, sample_w, sample_h).unwrap_or(0.0);
            let rgb = if bg_luma >= 0.55 {
                [0x1F, 0x23, 0x29]
            } else {
                [0xFA, 0xF8, 0xF5]
            };
            tints.push(GlyphTint { x0, y0, x1, y1, rgb });
        }
    }
    tints
}

fn lookup_glyph_tint(tints: &[GlyphTint], x: i32, y: i32) -> Option<[u8; 3]> {
    if tints.is_empty() {
        return None;
    }
    if let Some(t) = tints
        .iter()
        .find(|t| y >= t.y0 && y <= t.y1 && x >= t.x0 && x <= t.x1)
    {
        return Some(t.rgb);
    }
    // Fall back to the nearest glyph box in case serif overhangs extend past advance width.
    let mut best: Option<(i64, [u8; 3])> = None;
    for t in tints {
        let cx = (t.x0 + t.x1) / 2;
        let cy = (t.y0 + t.y1) / 2;
        let dx = (x - cx) as i64;
        let dy = (y - cy) as i64;
        let d2 = dx * dx + dy * dy;
        if best.is_none_or(|(best_d2, _)| d2 < best_d2) {
            best = Some((d2, t.rgb));
        }
    }
    best.map(|(_, rgb)| rgb)
}

fn build_stroke_surface(
    text_surface: &RgbaImage,
    radius: f32,
    color: crate::schema::Rgba,
) -> (RgbaImage, u32) {
    let r_ceil = radius.ceil().max(1.0) as i32;
    let pad = (r_ceil + 1) as u32;
    let sw = text_surface.width() as i32;
    let sh = text_surface.height() as i32;
    let dw = text_surface.width() + pad * 2;
    let dh = text_surface.height() + pad * 2;

    let mut offsets = Vec::new();
    for dy in -r_ceil..=r_ceil {
        for dx in -r_ceil..=r_ceil {
            let dist = ((dx * dx + dy * dy) as f32).sqrt();
            if dist <= radius + 0.8 {
                let weight = if dist <= radius {
                    1.0
                } else {
                    (1.0 - (dist - radius) / 0.8).clamp(0.0, 1.0)
                };
                offsets.push((dx, dy, weight));
            }
        }
    }

    let mut out = RgbaImage::new(dw, dh);
    for sy in 0..sh {
        for sx in 0..sw {
            let src_a = text_surface.get_pixel(sx as u32, sy as u32)[3] as f32 / 255.0;
            if src_a <= 0.01 {
                continue;
            }
            for &(ox, oy, weight) in &offsets {
                let tx = (sx + pad as i32 + ox) as u32;
                let ty = (sy + pad as i32 + oy) as u32;
                let a = (src_a * weight * color.a as f32).round().clamp(0.0, 255.0) as u8;
                let dst = out.get_pixel_mut(tx, ty);
                if a > dst[3] {
                    *dst = Rgba([color.r, color.g, color.b, a]);
                }
            }
        }
    }

    (out, pad)
}
