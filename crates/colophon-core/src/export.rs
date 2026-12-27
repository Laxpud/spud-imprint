use std::io::Cursor;

use image::codecs::jpeg::{JpegEncoder, PixelDensity};
use image::codecs::png::PngEncoder;
use image::codecs::tiff::TiffEncoder;
use image::codecs::webp::WebPEncoder;
use image::{ColorType, DynamicImage, ImageEncoder, RgbaImage};
use thiserror::Error;

use crate::geometry::{LayoutWarning, WarningCode};
use crate::schema::{ExportConfig, ExportFormat};

#[derive(Debug, Error)]
pub enum ExportError {
    #[error("image encoding failed: {0}")]
    Encode(#[from] image::ImageError),
}

pub struct EncodedImage {
    pub bytes: Vec<u8>,
    pub final_quality: Option<u8>,
    pub warnings: Vec<LayoutWarning>,
}

/// Encode an RGBA image into the configured format with optional DPI, ICC profile, and file size cap.
pub fn encode_image(
    rgba: &RgbaImage,
    export: &ExportConfig,
    write_dpi: bool,
    target_dpi: Option<f64>,
    icc_profile: Option<&[u8]>,
    max_file_size_kb: Option<u32>,
    min_quality: u8,
) -> Result<EncodedImage, ExportError> {
    let mut warnings = Vec::new();
    match export.format {
        ExportFormat::Jpeg => {
            let rgb = DynamicImage::ImageRgba8(rgba.clone()).to_rgb8();
            let high_q = export.quality.clamp(1, 100);
            let mut best_bytes = encode_jpeg(&rgb, high_q, write_dpi, target_dpi, icc_profile)?;
            let mut final_q = high_q;

            if let Some(limit_kb) = max_file_size_kb {
                let limit_bytes = limit_kb as usize * 1024;
                if best_bytes.len() > limit_bytes {
                    let low_q = min_quality.clamp(1, high_q);
                    let mut lo = low_q;
                    let mut hi = high_q;
                    let mut found: Option<(u8, Vec<u8>)> = None;
                    let mut lowest_bytes: Option<Vec<u8>> = None;

                    while lo <= hi {
                        let mid = lo + (hi - lo) / 2;
                        let candidate =
                            encode_jpeg(&rgb, mid, write_dpi, target_dpi, icc_profile)?;
                        if candidate.len() <= limit_bytes {
                            found = Some((mid, candidate));
                            if mid == high_q {
                                break;
                            }
                            lo = mid.saturating_add(1);
                        } else {
                            if mid == low_q {
                                lowest_bytes = Some(candidate);
                                break;
                            }
                            lowest_bytes = Some(candidate);
                            hi = mid.saturating_sub(1);
                        }
                    }

                    if let Some((q, bytes)) = found {
                        final_q = q;
                        best_bytes = bytes;
                    } else {
                        final_q = low_q;
                        best_bytes = match lowest_bytes {
                            Some(b) => b,
                            None => encode_jpeg(&rgb, low_q, write_dpi, target_dpi, icc_profile)?,
                        };
                        let actual_kb = (best_bytes.len() as u64).div_ceil(1024) as u32;
                        warnings.push(LayoutWarning {
                            code: WarningCode::FileSizeLimitExceeded {
                                target_kb: limit_kb,
                                actual_kb,
                                min_quality: low_q,
                            },
                            message: format!(
                                "encoded file size ({actual_kb} KB) exceeds limit ({limit_kb} KB) even at min_quality={low_q}"
                            ),
                        });
                    }
                }
            }

            Ok(EncodedImage {
                bytes: best_bytes,
                final_quality: Some(final_q),
                warnings,
            })
        }
        ExportFormat::Png => {
            let mut bytes = Vec::new();
            let mut encoder = PngEncoder::new(&mut bytes);
            if let Some(icc) = icc_profile {
                let _ = encoder.set_icc_profile(icc.to_vec());
            }
            encoder.write_image(rgba.as_raw(), rgba.width(), rgba.height(), ColorType::Rgba8.into())?;
            if write_dpi {
                if let Some(dpi) = target_dpi {
                    bytes = inject_png_phys_dpi(bytes, dpi);
                }
            }
            maybe_warn_size(&mut warnings, bytes.len(), max_file_size_kb, min_quality);
            Ok(EncodedImage {
                bytes,
                final_quality: None,
                warnings,
            })
        }
        ExportFormat::Webp => {
            let mut bytes = Vec::new();
            let mut encoder = WebPEncoder::new_lossless(&mut bytes);
            if let Some(icc) = icc_profile {
                let _ = encoder.set_icc_profile(icc.to_vec());
            }
            encoder.encode(rgba.as_raw(), rgba.width(), rgba.height(), ColorType::Rgba8.into())?;
            maybe_warn_size(&mut warnings, bytes.len(), max_file_size_kb, min_quality);
            Ok(EncodedImage {
                bytes,
                final_quality: None,
                warnings,
            })
        }
        ExportFormat::Tiff => {
            let rgb = DynamicImage::ImageRgba8(rgba.clone()).to_rgb8();
            let mut cursor = Cursor::new(Vec::new());
            let encoder = TiffEncoder::new(&mut cursor);
            encoder.write_image(rgb.as_raw(), rgb.width(), rgb.height(), ColorType::Rgb8.into())?;
            let bytes = cursor.into_inner();
            maybe_warn_size(&mut warnings, bytes.len(), max_file_size_kb, min_quality);
            Ok(EncodedImage {
                bytes,
                final_quality: None,
                warnings,
            })
        }
    }
}

fn encode_jpeg(
    rgb: &image::RgbImage,
    quality: u8,
    write_dpi: bool,
    target_dpi: Option<f64>,
    icc_profile: Option<&[u8]>,
) -> Result<Vec<u8>, ExportError> {
    let mut bytes = Vec::new();
    let mut encoder = JpegEncoder::new_with_quality(&mut bytes, quality);
    if write_dpi {
        if let Some(dpi) = target_dpi {
            let dpi_u16 = dpi.round().clamp(1.0, u16::MAX as f64) as u16;
            encoder.set_pixel_density(PixelDensity::dpi(dpi_u16));
        }
    }
    if let Some(icc) = icc_profile {
        let _ = encoder.set_icc_profile(icc.to_vec());
    }
    encoder.write_image(rgb.as_raw(), rgb.width(), rgb.height(), ColorType::Rgb8.into())?;
    Ok(bytes)
}

fn maybe_warn_size(
    warnings: &mut Vec<LayoutWarning>,
    byte_len: usize,
    max_file_size_kb: Option<u32>,
    min_quality: u8,
) {
    if let Some(limit_kb) = max_file_size_kb {
        let limit_bytes = limit_kb as usize * 1024;
        if byte_len > limit_bytes {
            let actual_kb = (byte_len as u64).div_ceil(1024) as u32;
            warnings.push(LayoutWarning {
                code: WarningCode::FileSizeLimitExceeded {
                    target_kb: limit_kb,
                    actual_kb,
                    min_quality,
                },
                message: format!(
                    "encoded file size ({actual_kb} KB) exceeds limit ({limit_kb} KB)"
                ),
            });
        }
    }
}

/// Insert a standard PNG `pHYs` chunk immediately after `IHDR` to record target DPI.
fn inject_png_phys_dpi(mut png_bytes: Vec<u8>, dpi: f64) -> Vec<u8> {
    // PNG signature (8 bytes) + IHDR chunk (4 len + 4 type + 13 data + 4 crc = 25 bytes).
    const INSERT_AT: usize = 33;
    if png_bytes.len() <= INSERT_AT {
        return png_bytes;
    }
    let ppm = (dpi / 0.0254).round().clamp(1.0, u32::MAX as f64) as u32;
    let mut chunk_data = Vec::with_capacity(13);
    chunk_data.extend_from_slice(b"pHYs");
    chunk_data.extend_from_slice(&ppm.to_be_bytes());
    chunk_data.extend_from_slice(&ppm.to_be_bytes());
    chunk_data.push(1); // unit specifier: meter
    let crc = crc32_ieee(&chunk_data);

    let mut chunk = Vec::with_capacity(21);
    chunk.extend_from_slice(&9u32.to_be_bytes());
    chunk.extend_from_slice(&chunk_data);
    chunk.extend_from_slice(&crc.to_be_bytes());

    let tail = png_bytes.split_off(INSERT_AT);
    png_bytes.extend_from_slice(&chunk);
    png_bytes.extend_from_slice(&tail);
    png_bytes
}

fn crc32_ieee(data: &[u8]) -> u32 {
    let mut crc = 0xFFFF_FFFFu32;
    for &byte in data {
        crc ^= byte as u32;
        for _ in 0..8 {
            let mask = (crc & 1).wrapping_neg();
            crc = (crc >> 1) ^ (0xEDB8_8320 & mask);
        }
    }
    !crc
}
