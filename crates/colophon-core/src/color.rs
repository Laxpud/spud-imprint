use std::fs;
use std::path::Path;

use moxcms::{ColorProfile, Layout, TransformOptions};
use thiserror::Error;

use crate::schema::IccPolicy;

#[derive(Debug, Error)]
pub enum ColorError {
    #[error("failed to read custom ICC profile '{path}': {source}")]
    ReadProfile {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("invalid custom ICC profile '{path}': {message}")]
    InvalidCustomProfile { path: String, message: String },
    #[error("ICC color transform failed: {0}")]
    Transform(String),
}

/// Process 8-bit RGBA pixels according to the output profile's ICC policy.
/// Returns the ICC profile bytes that should be embedded in the encoded output file.
pub fn process_icc_rgba8(
    pixels: &mut [u8],
    width: u32,
    height: u32,
    source_icc: Option<&[u8]>,
    policy: IccPolicy,
    custom_icc_path: Option<&Path>,
) -> Result<Option<Vec<u8>>, ColorError> {
    let _ = (width, height);
    match policy {
        IccPolicy::Preserve => Ok(source_icc.map(ToOwned::to_owned)),
        IccPolicy::Srgb => {
            let dst = ColorProfile::new_srgb();
            let dst_icc = dst.encode().ok();
            let Some(src_bytes) = source_icc else {
                return Ok(dst_icc);
            };
            let Ok(src) = ColorProfile::new_from_slice(src_bytes) else {
                return Ok(dst_icc);
            };
            let transform = src
                .create_transform_8bit(
                    Layout::Rgba,
                    &dst,
                    Layout::Rgba,
                    TransformOptions::default(),
                )
                .map_err(|e| ColorError::Transform(e.to_string()))?;
            let src_copy = pixels.to_vec();
            transform
                .transform(&src_copy, pixels)
                .map_err(|e| ColorError::Transform(e.to_string()))?;
            Ok(dst_icc)
        }
        IccPolicy::Custom => {
            let path = custom_icc_path.ok_or_else(|| ColorError::InvalidCustomProfile {
                path: String::new(),
                message: "icc_profile_path is required for custom ICC policy".to_string(),
            })?;
            let dst_bytes = fs::read(path).map_err(|source| ColorError::ReadProfile {
                path: path.display().to_string(),
                source,
            })?;
            let dst = ColorProfile::new_from_slice(&dst_bytes).map_err(|e| {
                ColorError::InvalidCustomProfile {
                    path: path.display().to_string(),
                    message: e.to_string(),
                }
            })?;
            let src = source_icc
                .and_then(|bytes| ColorProfile::new_from_slice(bytes).ok())
                .unwrap_or_else(ColorProfile::new_srgb);
            let transform = src
                .create_transform_8bit(
                    Layout::Rgba,
                    &dst,
                    Layout::Rgba,
                    TransformOptions::default(),
                )
                .map_err(|e| ColorError::Transform(e.to_string()))?;
            let src_copy = pixels.to_vec();
            transform
                .transform(&src_copy, pixels)
                .map_err(|e| ColorError::Transform(e.to_string()))?;
            Ok(Some(dst_bytes))
        }
    }
}
