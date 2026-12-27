use std::fs::File;
use std::io::BufReader;
use std::path::Path;

use exif::{In, Reader, Tag, Value};
use little_exif::exif_tag::ExifTag;
use little_exif::ifd::ExifTagGroup;
use little_exif::filetype::FileExtension;
use little_exif::metadata::Metadata as LittleMetadata;
use serde::{Deserialize, Serialize};
use thiserror::Error;

use crate::schema::{ExifPolicy, ExportFormat};

#[derive(Debug, Error)]
pub enum MetadataError {
    #[error("failed to apply EXIF policy: {0}")]
    Write(String),
}

#[derive(Debug, Clone, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct PhotoMetadata {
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

/// Read structured EXIF fields using pure-Rust `kamadak-exif`.
/// Missing or unreadable EXIF safely returns `PhotoMetadata::default()`.
pub fn read_photo_metadata(path: &Path) -> PhotoMetadata {
    let mut meta = PhotoMetadata {
        orientation: 1,
        ..PhotoMetadata::default()
    };

    let Ok(file) = File::open(path) else {
        return meta;
    };
    let mut reader = BufReader::new(file);
    let Ok(exif) = Reader::new().read_from_container(&mut reader) else {
        return meta;
    };

    meta.has_exif = true;
    meta.make = get_ascii(&exif, Tag::Make);
    meta.model = get_ascii(&exif, Tag::Model);
    meta.lens = get_ascii(&exif, Tag::LensModel);

    if let Some(val) = get_rational_f64(&exif, Tag::FocalLength) {
        meta.focal_length = Some(format!("{}mm", trim_float(val)));
    }
    if let Some(val) = get_uint(&exif, Tag::FocalLengthIn35mmFilm) {
        meta.focal_length_35mm = Some(format!("{val}mm"));
    }
    if let Some(val) = get_rational_f64(&exif, Tag::FNumber) {
        meta.aperture = Some(format!("f/{}", trim_float(val)));
    }
    if let Some(val) = get_rational_f64(&exif, Tag::ExposureTime) {
        meta.shutter_speed = format_exposure_time(val);
    }
    if let Some(val) = get_uint(&exif, Tag::PhotographicSensitivity) {
        meta.iso = Some(val.to_string());
    }
    if let Some(raw_dt) = get_ascii(&exif, Tag::DateTimeOriginal)
        .or_else(|| get_ascii(&exif, Tag::DateTimeDigitized))
        .or_else(|| get_ascii(&exif, Tag::DateTime))
    {
        if let Some(date_part) = raw_dt.split_whitespace().next() {
            meta.date = Some(date_part.replace(':', "-"));
        }
        meta.datetime = Some(raw_dt);
    }
    if let Some(orient) = get_uint(&exif, Tag::Orientation) {
        meta.orientation = orient.max(1);
    }

    meta
}

/// Apply the configured EXIF preservation/stripping policy to encoded image bytes.
pub fn apply_exif_policy(
    source_path: &Path,
    encoded_bytes: Vec<u8>,
    format: ExportFormat,
    policy: ExifPolicy,
    pixels_oriented: bool,
) -> Result<Vec<u8>, MetadataError> {
    if policy == ExifPolicy::StripAll {
        return Ok(encoded_bytes);
    }

    let Some(file_ext) = map_export_format_to_extension(format) else {
        return Ok(encoded_bytes);
    };

    let Ok(mut metadata) = LittleMetadata::new_from_path(source_path) else {
        return Ok(encoded_bytes);
    };

    if pixels_oriented {
        // Pixels have already been rotated upright, so reset Orientation to avoid double rotation.
        metadata.set_tag(ExifTag::Orientation(vec![1]));
    }

    if policy == ExifPolicy::StripSensitive {
        strip_sensitive_tags(&mut metadata);
    }

    let mut output = encoded_bytes;
    match metadata.write_to_vec(&mut output, file_ext) {
        Ok(()) => Ok(output),
        Err(err) => {
            // Fall back safely for TIFF or container combinations unsupported by little_exif.
            if matches!(format, ExportFormat::Tiff) {
                Ok(output)
            } else {
                Err(MetadataError::Write(err.to_string()))
            }
        }
    }
}

fn map_export_format_to_extension(format: ExportFormat) -> Option<FileExtension> {
    match format {
        ExportFormat::Jpeg => Some(FileExtension::JPEG),
        ExportFormat::Png => Some(FileExtension::PNG {
            as_zTXt_chunk: false,
        }),
        ExportFormat::Webp => Some(FileExtension::WEBP),
        ExportFormat::Tiff => None,
    }
}

fn strip_sensitive_tags(metadata: &mut LittleMetadata) {
    // Strip all GPS tags by raw id and group.
    let gps_tags: Vec<ExifTag> = metadata
        .into_iter()
        .filter(|tag| {
            tag.get_group() == ExifTagGroup::GPS
                || matches!(
                    tag,
                    ExifTag::GPSInfo(_)
                        | ExifTag::SerialNumber(_)
                        | ExifTag::LensSerialNumber(_)
                        | ExifTag::OwnerName(_)
                        | ExifTag::MakerNote(_)
                )
        })
        .cloned()
        .collect();

    for tag in gps_tags {
        metadata.remove_tag(tag);
    }

    // Explicitly remove common serial/owner tags by raw tag ID if present as Unknown.
    for raw_id in [
        0x8825, // GPSInfo IFD pointer
        0x927C, // MakerNote
        0xA431, // BodySerialNumber
        0xA430, // CameraOwnerName
        0xA435, // LensSerialNumber
    ] {
        metadata.remove_tag_by_hex_group(raw_id, ExifTagGroup::GENERIC);
        metadata.remove_tag_by_hex_group(raw_id, ExifTagGroup::EXIF);
    }
}

fn get_ascii(exif: &exif::Exif, tag: Tag) -> Option<String> {
    let field = exif.get_field(tag, In::PRIMARY)?;
    match &field.value {
        Value::Ascii(items) => items
            .first()
            .and_then(|bytes| std::str::from_utf8(bytes).ok())
            .map(|s| s.trim_matches('\0').trim().to_string())
            .filter(|s| !s.is_empty()),
        _ => {
            let s = field
                .display_value()
                .to_string()
                .trim_matches('"')
                .trim()
                .to_string();
            if s.is_empty() {
                None
            } else {
                Some(s)
            }
        }
    }
}

fn get_uint(exif: &exif::Exif, tag: Tag) -> Option<u32> {
    exif.get_field(tag, In::PRIMARY)?.value.get_uint(0)
}

fn get_rational_f64(exif: &exif::Exif, tag: Tag) -> Option<f64> {
    let field = exif.get_field(tag, In::PRIMARY)?;
    match &field.value {
        Value::Rational(items) => {
            let r = items.first()?;
            if r.denom == 0 {
                return None;
            }
            Some(r.num as f64 / r.denom as f64)
        }
        Value::SRational(items) => {
            let r = items.first()?;
            if r.denom == 0 {
                return None;
            }
            Some(r.num as f64 / r.denom as f64)
        }
        _ => None,
    }
}

fn format_exposure_time(seconds: f64) -> Option<String> {
    if !seconds.is_finite() || seconds <= 0.0 {
        return None;
    }
    if seconds < 1.0 {
        let denom = (1.0 / seconds).round().max(1.0) as u32;
        Some(format!("1/{denom}s"))
    } else {
        Some(format!("{}s", trim_float(seconds)))
    }
}

fn trim_float(value: f64) -> String {
    let rounded = (value * 10.0).round() / 10.0;
    if (rounded.fract()).abs() < 1e-6 {
        format!("{}", rounded.round() as i64)
    } else {
        format!("{rounded:.1}")
    }
}
