use std::path::Path;

use fast_image_resize::images::Image as FirImage;
use fast_image_resize::{FilterType, PixelType, ResizeAlg, ResizeOptions, Resizer};
use image::{DynamicImage, ImageDecoder, ImageReader, Rgba, RgbaImage};
use thiserror::Error;
use tiny_skia::{FillRule, Paint, PathBuilder, Pixmap, Transform};

use crate::geometry::ResolvedLayout;
use crate::metadata::{read_photo_metadata, PhotoMetadata};
use crate::schema::{BackgroundConfig, BlurFitMode, Color, Length, StyleBody};

#[derive(Debug, Error)]
pub enum ImagingError {
    #[error("failed to open image '{path}': {source}")]
    Open {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("failed to decode image '{path}': {source}")]
    Decode {
        path: String,
        #[source]
        source: image::ImageError,
    },
    #[error("image resize error: {0}")]
    Resize(String),
    #[error("invalid color: {0}")]
    Color(String),
    #[error("failed to allocate rendering surface ({width}x{height})")]
    SurfaceAllocation { width: u32, height: u32 },
}

pub struct LoadedPhoto {
    pub image: RgbaImage,
    pub icc_profile: Option<Vec<u8>>,
    pub metadata: PhotoMetadata,
    pub oriented: bool,
}

/// Load a photo from disk, extract its ICC profile and EXIF metadata, and optionally apply EXIF orientation.
pub fn load_photo(path: &Path, auto_orient: bool) -> Result<LoadedPhoto, ImagingError> {
    let reader = ImageReader::open(path)
        .map_err(|source| ImagingError::Open {
            path: path.display().to_string(),
            source,
        })?
        .with_guessed_format()
        .map_err(|source| ImagingError::Open {
            path: path.display().to_string(),
            source,
        })?;

    let mut decoder = reader.into_decoder().map_err(|source| ImagingError::Decode {
        path: path.display().to_string(),
        source,
    })?;

    let icc_profile = decoder.icc_profile().ok().flatten();
    let orientation = decoder.orientation().ok();
    let mut dynamic =
        DynamicImage::from_decoder(decoder).map_err(|source| ImagingError::Decode {
            path: path.display().to_string(),
            source,
        })?;

    let mut oriented = false;
    if auto_orient {
        if let Some(orient) = orientation {
            dynamic.apply_orientation(orient);
            oriented = true;
        }
    }

    let metadata = read_photo_metadata(path);
    Ok(LoadedPhoto {
        image: dynamic.to_rgba8(),
        icc_profile,
        metadata,
        oriented,
    })
}

/// High-quality Lanczos3 resize for 8-bit RGBA images using `fast_image_resize`.
pub fn resize_rgba_lanczos3(
    src: &RgbaImage,
    dst_w: u32,
    dst_h: u32,
) -> Result<RgbaImage, ImagingError> {
    let dst_w = dst_w.max(1);
    let dst_h = dst_h.max(1);
    if src.width() == dst_w && src.height() == dst_h {
        return Ok(src.clone());
    }

    let src_fir = FirImage::from_vec_u8(
        src.width(),
        src.height(),
        src.as_raw().clone(),
        PixelType::U8x4,
    )
    .map_err(|e| ImagingError::Resize(e.to_string()))?;

    let mut dst_fir = FirImage::new(dst_w, dst_h, PixelType::U8x4);
    let mut resizer = Resizer::new();
    let options = ResizeOptions::new().resize_alg(ResizeAlg::Convolution(FilterType::Lanczos3));
    resizer
        .resize(&src_fir, &mut dst_fir, &options)
        .map_err(|e| ImagingError::Resize(e.to_string()))?;

    RgbaImage::from_raw(dst_w, dst_h, dst_fir.into_vec())
        .ok_or_else(|| ImagingError::Resize("failed to rebuild resized RGBA buffer".to_string()))
}

/// Render the background, drop shadow, rounded corners, and placed photo into a canvas RGBA image.
pub fn render_frame_rgba(
    photo: &RgbaImage,
    style: &StyleBody,
    layout: &ResolvedLayout,
) -> Result<RgbaImage, ImagingError> {
    let canvas_w = layout.canvas_width;
    let canvas_h = layout.canvas_height;
    let short_edge = canvas_w.min(canvas_h) as f64;
    let dpi = layout.target_dpi;

    let mut canvas = match &style.background {
        BackgroundConfig::Solid(solid) => {
            let rgba = parse_color(&solid.color)?;
            RgbaImage::from_pixel(canvas_w, canvas_h, Rgba([rgba.r, rgba.g, rgba.b, 255]))
        }
        BackgroundConfig::BlurredPhoto(blurred) => {
            let fallback = parse_color(&blurred.fallback_color)?;
            let mut base = RgbaImage::from_pixel(
                canvas_w,
                canvas_h,
                Rgba([fallback.r, fallback.g, fallback.b, 255]),
            );
            let canvas_ratio = canvas_w as f64 / canvas_h as f64;
            let photo_ratio = photo.width() as f64 / photo.height() as f64;
            let base_scale = match blurred.fit_mode {
                BlurFitMode::Cover => {
                    if photo_ratio > canvas_ratio {
                        canvas_h as f64 / photo.height() as f64
                    } else {
                        canvas_w as f64 / photo.width() as f64
                    }
                }
                BlurFitMode::Contain => {
                    if photo_ratio > canvas_ratio {
                        canvas_w as f64 / photo.width() as f64
                    } else {
                        canvas_h as f64 / photo.height() as f64
                    }
                }
            };
            let scale = base_scale * blurred.extra_scale;
            let bg_w = (photo.width() as f64 * scale).round().max(1.0) as u32;
            let bg_h = (photo.height() as f64 * scale).round().max(1.0) as u32;
            let resized_bg = resize_rgba_lanczos3(photo, bg_w, bg_h)?;
            let blur_px = length_to_px(&blurred.blur_radius, short_edge, dpi) as f32;
            let blurred_bg = fast_gaussian_blur_rgba(&resized_bg, blur_px);
            let bx = (canvas_w as i32 - bg_w as i32) / 2;
            let by = (canvas_h as i32 - bg_h as i32) / 2;
            composite_source_over(&mut base, &blurred_bg, bx, by, blurred.opacity as f32);
            base
        }
    };

    let pr = layout.photo_rect;
    let corner_radius = length_to_px(&style.photo.corner_radius, short_edge, dpi) as f32;

    if style.photo.shadow.enabled {
        let shadow_color = parse_color(&style.photo.shadow.color)?;
        let off_x = length_to_px(&style.photo.shadow.offset_x, short_edge, dpi).round() as i32;
        let off_y = length_to_px(&style.photo.shadow.offset_y, short_edge, dpi).round() as i32;
        let blur_px = length_to_px(&style.photo.shadow.blur_radius, short_edge, dpi) as f32;
        let pad = (blur_px * 3.0).ceil() as u32 + 2;
        let sw = pr.width.saturating_add(pad * 2);
        let sh = pr.height.saturating_add(pad * 2);

        let mut shadow_layer = draw_rounded_rect_rgba(
            sw,
            sh,
            pad as f32,
            pad as f32,
            pr.width as f32,
            pr.height as f32,
            corner_radius,
            [shadow_color.r, shadow_color.g, shadow_color.b, shadow_color.a],
        )?;

        if blur_px > 0.25 {
            shadow_layer = fast_gaussian_blur_rgba(&shadow_layer, blur_px);
        }

        let sx = pr.x + off_x - pad as i32;
        let sy = pr.y + off_y - pad as i32;
        composite_source_over(&mut canvas, &shadow_layer, sx, sy, 1.0);
    }

    let mut resized_photo = resize_rgba_lanczos3(photo, pr.width, pr.height)?;
    if corner_radius > 0.25 {
        let mask = draw_rounded_rect_rgba(
            pr.width,
            pr.height,
            0.0,
            0.0,
            pr.width as f32,
            pr.height as f32,
            corner_radius,
            [255, 255, 255, 255],
        )?;
        for (dst, m) in resized_photo.pixels_mut().zip(mask.pixels()) {
            dst[3] = ((dst[3] as u16 * m[3] as u16 + 127) / 255) as u8;
        }
    }

    composite_source_over(&mut canvas, &resized_photo, pr.x, pr.y, 1.0);
    Ok(canvas)
}

/// Pure-Rust approximate Gaussian blur using 3 separable box-blur passes.
/// Automatically downsamples very large radii for fast execution on print/4K canvases.
pub fn fast_gaussian_blur_rgba(src: &RgbaImage, radius: f32) -> RgbaImage {
    if radius <= 0.25 || src.width() == 0 || src.height() == 0 {
        return src.clone();
    }

    // Downsample when radius is large so huge radii stay fast and smooth.
    let target_blur_radius = 12.0_f32;
    if radius > target_blur_radius * 1.5 && src.width() > 64 && src.height() > 64 {
        let factor = (radius / target_blur_radius).min(src.width().min(src.height()) as f32 / 16.0);
        let small_w = (src.width() as f32 / factor).round().max(1.0) as u32;
        let small_h = (src.height() as f32 / factor).round().max(1.0) as u32;
        if let Ok(small) = resize_rgba_lanczos3(src, small_w, small_h) {
            let blurred_small = box_blur_three_passes(&small, (radius / factor).round() as usize);
            if let Ok(upscaled) = resize_rgba_lanczos3(&blurred_small, src.width(), src.height()) {
                return upscaled;
            }
        }
    }

    box_blur_three_passes(src, radius.round().max(1.0) as usize)
}

fn box_blur_three_passes(src: &RgbaImage, radius: usize) -> RgbaImage {
    let w = src.width() as usize;
    let h = src.height() as usize;
    if radius == 0 || w == 0 || h == 0 {
        return src.clone();
    }
    let boxes = boxes_for_gauss(radius as f32, 3);
    let mut current = src.as_raw().clone();
    let mut temp = vec![0u8; current.len()];

    for box_size in boxes {
        let r = ((box_size - 1) / 2).max(1);
        box_blur_h(&current, &mut temp, w, h, r);
        box_blur_v(&temp, &mut current, w, h, r);
    }

    RgbaImage::from_raw(src.width(), src.height(), current).expect("same buffer size")
}

fn boxes_for_gauss(sigma: f32, n: usize) -> Vec<usize> {
    let w_ideal = ((12.0 * sigma * sigma / n as f32) + 1.0).sqrt();
    let mut wl = w_ideal.floor() as usize;
    if wl % 2 == 0 {
        wl = wl.saturating_sub(1);
    }
    let wu = wl + 2;
    let m_ideal = (12.0 * sigma * sigma
        - (n * wl * wl) as f32
        - (4 * n * wl) as f32
        - (3 * n) as f32)
        / (-4.0 * wl as f32 - 4.0);
    let m = m_ideal.round().clamp(0.0, n as f32) as usize;
    (0..n).map(|i| if i < m { wl } else { wu }).collect()
}

fn box_blur_h(src: &[u8], dst: &mut [u8], w: usize, h: usize, r: usize) {
    let window = (r * 2 + 1) as f32;
    let inv = 1.0 / window;
    for y in 0..h {
        let row = y * w * 4;
        let mut sum = [0u32; 4];
        let first = [src[row], src[row + 1], src[row + 2], src[row + 3]];
        for c in 0..4 {
            sum[c] += first[c] as u32 * (r as u32 + 1);
        }
        for i in 1..=r {
            let x = i.min(w - 1);
            let idx = row + x * 4;
            for c in 0..4 {
                sum[c] += src[idx + c] as u32;
            }
        }
        for x in 0..w {
            let out_idx = row + x * 4;
            for c in 0..4 {
                dst[out_idx + c] = (sum[c] as f32 * inv).round().clamp(0.0, 255.0) as u8;
            }
            let add_x = (x + r + 1).min(w - 1);
            let sub_x = x.saturating_sub(r);
            let add_idx = row + add_x * 4;
            let sub_idx = row + sub_x * 4;
            for c in 0..4 {
                sum[c] = sum[c] + src[add_idx + c] as u32 - src[sub_idx + c] as u32;
            }
        }
    }
}

fn box_blur_v(src: &[u8], dst: &mut [u8], w: usize, h: usize, r: usize) {
    let window = (r * 2 + 1) as f32;
    let inv = 1.0 / window;
    for x in 0..w {
        let mut sum = [0u32; 4];
        let top_idx = x * 4;
        for c in 0..4 {
            sum[c] += src[top_idx + c] as u32 * (r as u32 + 1);
        }
        for i in 1..=r {
            let y = i.min(h - 1);
            let idx = (y * w + x) * 4;
            for c in 0..4 {
                sum[c] += src[idx + c] as u32;
            }
        }
        for y in 0..h {
            let out_idx = (y * w + x) * 4;
            for c in 0..4 {
                dst[out_idx + c] = (sum[c] as f32 * inv).round().clamp(0.0, 255.0) as u8;
            }
            let add_y = (y + r + 1).min(h - 1);
            let sub_y = y.saturating_sub(r);
            let add_idx = (add_y * w + x) * 4;
            let sub_idx = (sub_y * w + x) * 4;
            for c in 0..4 {
                sum[c] = sum[c] + src[add_idx + c] as u32 - src[sub_idx + c] as u32;
            }
        }
    }
}

#[allow(clippy::too_many_arguments)]
pub(crate) fn draw_rounded_rect_rgba(
    surface_w: u32,
    surface_h: u32,
    x: f32,
    y: f32,
    w: f32,
    h: f32,
    radius: f32,
    rgba: [u8; 4],
) -> Result<RgbaImage, ImagingError> {
    let mut pixmap = Pixmap::new(surface_w.max(1), surface_h.max(1)).ok_or(
        ImagingError::SurfaceAllocation {
            width: surface_w,
            height: surface_h,
        },
    )?;
    let r = radius.max(0.0).min(w / 2.0).min(h / 2.0);
    let path = build_rounded_rect_path(x, y, w, h, r)
        .ok_or_else(|| ImagingError::Resize("failed to build rounded rectangle path".into()))?;

    let mut paint = Paint::default();
    paint.set_color_rgba8(rgba[0], rgba[1], rgba[2], rgba[3]);
    paint.anti_alias = true;
    pixmap.fill_path(&path, &paint, FillRule::Winding, Transform::identity(), None);

    // tiny-skia stores premultiplied RGBA; convert back to straight RGBA for compositing.
    let mut out = vec![0u8; (surface_w * surface_h * 4) as usize];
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
        let af = 255.0 / a as f32;
        dst[0] = (src[0] as f32 * af).round().clamp(0.0, 255.0) as u8;
        dst[1] = (src[1] as f32 * af).round().clamp(0.0, 255.0) as u8;
        dst[2] = (src[2] as f32 * af).round().clamp(0.0, 255.0) as u8;
        dst[3] = a;
    }

    RgbaImage::from_raw(surface_w, surface_h, out).ok_or(ImagingError::SurfaceAllocation {
        width: surface_w,
        height: surface_h,
    })
}

fn build_rounded_rect_path(x: f32, y: f32, w: f32, h: f32, r: f32) -> Option<tiny_skia::Path> {
    let mut pb = PathBuilder::new();
    if r <= 0.01 {
        pb.move_to(x, y);
        pb.line_to(x + w, y);
        pb.line_to(x + w, y + h);
        pb.line_to(x, y + h);
        pb.close();
        return pb.finish();
    }
    // Cubic Bezier circle quarter approximation constant.
    let k = 0.552_284_8 * r;
    let x1 = x + w;
    let y1 = y + h;
    pb.move_to(x + r, y);
    pb.line_to(x1 - r, y);
    pb.cubic_to(x1 - r + k, y, x1, y + r - k, x1, y + r);
    pb.line_to(x1, y1 - r);
    pb.cubic_to(x1, y1 - r + k, x1 - r + k, y1, x1 - r, y1);
    pb.line_to(x + r, y1);
    pb.cubic_to(x + r - k, y1, x, y1 - r + k, x, y1 - r);
    pb.line_to(x, y + r);
    pb.cubic_to(x, y + r - k, x + r - k, y, x + r, y);
    pb.close();
    pb.finish()
}

pub(crate) fn composite_source_over(
    dst: &mut RgbaImage,
    src: &RgbaImage,
    offset_x: i32,
    offset_y: i32,
    opacity: f32,
) {
    let dw = dst.width() as i32;
    let dh = dst.height() as i32;
    let sw = src.width() as i32;
    let sh = src.height() as i32;
    let op = opacity.clamp(0.0, 1.0);
    if op <= 0.0 {
        return;
    }

    let start_x = offset_x.max(0);
    let start_y = offset_y.max(0);
    let end_x = (offset_x + sw).min(dw);
    let end_y = (offset_y + sh).min(dh);

    for dy in start_y..end_y {
        let sy = (dy - offset_y) as u32;
        for dx in start_x..end_x {
            let sx = (dx - offset_x) as u32;
            let sp = src.get_pixel(sx, sy);
            let sa = (sp[3] as f32 / 255.0) * op;
            if sa <= 0.0 {
                continue;
            }
            let dp = dst.get_pixel_mut(dx as u32, dy as u32);
            let da = dp[3] as f32 / 255.0;
            let out_a = sa + da * (1.0 - sa);
            if out_a <= 0.0 {
                continue;
            }
            for c in 0..3 {
                let sc = sp[c] as f32;
                let dc = dp[c] as f32;
                let blended = (sc * sa + dc * da * (1.0 - sa)) / out_a;
                dp[c] = blended.round().clamp(0.0, 255.0) as u8;
            }
            dp[3] = (out_a * 255.0).round().clamp(0.0, 255.0) as u8;
        }
    }
}

fn length_to_px(length: &Length, short_edge: f64, dpi: Option<f64>) -> f64 {
    length.to_px(short_edge, dpi).unwrap_or(0.0)
}

fn parse_color(color: &Color) -> Result<crate::schema::Rgba, ImagingError> {
    color.parse_rgba().map_err(ImagingError::Color)
}
