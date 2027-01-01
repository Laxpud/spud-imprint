use std::fs;
use std::path::{Path, PathBuf};
use std::sync::atomic::AtomicBool;
use std::sync::Mutex;
use std::time::{SystemTime, UNIX_EPOCH};

use colophon_core::{
    builtin_profile, builtin_style, encode_image, load_photo, process_icc_rgba8,
    read_photo_metadata, render_frame_rgba, render_preview, render_single, run_batch_cancellable,
    solve_layout, Aspect, ColorConfig, ExifPolicy, ExportConfig, ExportFormat, IccPolicy,
    MetadataConfig, PrintTarget, ProfileBody, RenderOptions, SocialTarget, TargetConfig,
    VideoTarget, WarningCode,
};
use image::{ImageBuffer, Rgb, Rgba, RgbaImage};
use little_exif::exif_tag::ExifTag;
use little_exif::metadata::Metadata as LittleMetadata;
use moxcms::ColorProfile;

fn fixture_exif_path() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/fixtures/sample_exif.jpg")
}

fn unique_temp_dir(name: &str) -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = std::env::temp_dir().join(format!("colophon_pipeline_{name}_{nanos}"));
    fs::create_dir_all(&dir).expect("create temp dir");
    dir
}

fn read_jpeg_jfif_dpi(bytes: &[u8]) -> Option<(u16, u16)> {
    let mut i = 2;
    while i + 4 < bytes.len() {
        if bytes[i] != 0xFF {
            i += 1;
            continue;
        }
        let marker = bytes[i + 1];
        if marker == 0xD9 || marker == 0xDA {
            break;
        }
        let len = u16::from_be_bytes([bytes[i + 2], bytes[i + 3]]) as usize;
        if marker == 0xE0 && i + 2 + len <= bytes.len() && &bytes[i + 4..i + 9] == b"JFIF\0" {
            let units = bytes[i + 11];
            let x_dens = u16::from_be_bytes([bytes[i + 12], bytes[i + 13]]);
            let y_dens = u16::from_be_bytes([bytes[i + 14], bytes[i + 15]]);
            if units == 1 {
                return Some((x_dens, y_dens));
            }
        }
        i += 2 + len;
    }
    None
}

#[test]
fn reads_exif_fixture_and_renders_print_social_video() {
    let fixture = fixture_exif_path();
    assert!(fixture.is_file(), "missing fixture: {}", fixture.display());

    let meta = read_photo_metadata(&fixture);
    assert!(meta.has_exif, "sample_exif.jpg should contain EXIF");

    let dir = unique_temp_dir("three_modes");
    let style = builtin_style("gallery-bottom-bar").expect("style");

    // 1. Print (4x6 @ 300 DPI)
    let print_profile = builtin_profile("print-4x6-300dpi").expect("print");
    let print_out = dir.join("out_print.jpeg");
    let report = render_single(&fixture, &print_out, &style, &print_profile, true)
        .expect("render print");
    let print_bytes = fs::read(&report.output).expect("read print output");
    assert_eq!(read_jpeg_jfif_dpi(&print_bytes), Some((300, 300)));
    let decoded = image::open(&report.output).expect("decode print");
    assert_eq!(
        (decoded.width(), decoded.height()),
        (report.layout.canvas_width, report.layout.canvas_height)
    );

    // 2. Social (max 2048px, sRGB, strip sensitive)
    let social_profile = builtin_profile("social-2048-srgb").expect("social");
    let social_out = dir.join("out_social.jpeg");
    let s_report = render_single(&fixture, &social_out, &style, &social_profile, true)
        .expect("render social");
    let s_decoded = image::open(&s_report.output).expect("decode social");
    assert!(s_decoded.width().max(s_decoded.height()) <= 2048);

    // 3. Video (exact 1280x720)
    let mut video_profile = builtin_profile("video-4k-16x9").expect("video");
    video_profile.target = TargetConfig::Video(VideoTarget {
        width_px: 1280,
        height_px: 720,
        allow_upscale: false,
    });
    let video_out = dir.join("out_video.png");
    let v_report = render_single(&fixture, &video_out, &style, &video_profile, true)
        .expect("render video");
    let v_decoded = image::open(&v_report.output).expect("decode video");
    assert_eq!((v_decoded.width(), v_decoded.height()), (1280, 720));
    let v_meta = read_photo_metadata(&v_report.output);
    assert!(!v_meta.has_exif, "video StripAll must omit EXIF");

    let _ = fs::remove_dir_all(dir);
}

#[test]
fn print_png_contains_phys_dpi_and_warns_when_upscaled_low_dpi() {
    let dir = unique_temp_dir("print_png");
    let src = dir.join("tiny.png");
    let img = ImageBuffer::from_fn(200, 150, |x, y| {
        Rgb([(x % 256) as u8, (y % 256) as u8, 128])
    });
    img.save(&src).expect("save tiny png");

    let style = builtin_style("minimal-white").expect("style");
    let profile = ProfileBody {
        meta: None,
        target: TargetConfig::Print(PrintTarget {
            dpi: 300.0,
            width_mm: Some(152.4),
            height_mm: Some(101.6),
            auto_orient: true,
            aspect: None,
            long_edge_mm: None,
            short_edge_mm: None,
            min_effective_dpi: 240.0,
            allow_upscale: true,
        }),
        color: ColorConfig::default(),
        metadata: MetadataConfig::default(),
        export: ExportConfig {
            format: ExportFormat::Png,
            quality: 100,
            write_dpi: Some(true),
        },
    };

    let out = dir.join("print.png");
    let report = render_single(&src, &out, &style, &profile, true).expect("render print png");
    assert!(report.warnings.iter().any(|w| matches!(
        w.code,
        WarningCode::EffectiveDpiBelowThreshold { .. }
    )));
    let bytes = fs::read(&report.output).expect("read png");
    assert!(
        bytes.windows(4).any(|w| w == b"pHYs"),
        "PNG must contain pHYs DPI chunk"
    );

    let _ = fs::remove_dir_all(dir);
}

#[test]
fn social_file_size_cap_reduces_quality_or_warns() {
    // Build a noisy high-entropy image so JPEG encoding exceeds a tiny KB cap.
    let mut state = 0x1234_5678u32;
    let img = RgbaImage::from_fn(800, 600, |_, _| {
        state = state.wrapping_mul(1664525).wrapping_add(1013904223);
        let r = (state >> 24) as u8;
        state = state.wrapping_mul(1664525).wrapping_add(1013904223);
        let g = (state >> 24) as u8;
        state = state.wrapping_mul(1664525).wrapping_add(1013904223);
        let b = (state >> 24) as u8;
        Rgba([r, g, b, 255])
    });

    let export = ExportConfig {
        format: ExportFormat::Jpeg,
        quality: 95,
        write_dpi: Some(false),
    };
    let encoded_full = encode_image(&img, &export, false, None, None, None, 60).expect("encode full");
    let encoded = encode_image(&img, &export, false, None, None, Some(5), 60).expect("encode");
    assert_eq!(encoded.final_quality, Some(60));
    assert!(encoded
        .warnings
        .iter()
        .any(|w| matches!(w.code, WarningCode::FileSizeLimitExceeded { .. })));

    let encoded_min = encode_image(
        &img,
        &ExportConfig {
            format: ExportFormat::Jpeg,
            quality: 40,
            write_dpi: Some(false),
        },
        false,
        None,
        None,
        None,
        40,
    )
    .expect("encode min");
    // Pick a cap comfortably between quality 40 and quality 95 so binary search must converge.
    let target_kb = ((encoded_min.bytes.len() + encoded_full.bytes.len()) / 2 / 1024) as u32;
    let encoded_mid =
        encode_image(&img, &export, false, None, None, Some(target_kb), 40).expect("encode mid");
    assert!(
        encoded_mid.final_quality.unwrap() < 95,
        "binary search should lower quality below 95"
    );
    assert!(
        encoded_mid.bytes.len() <= target_kb as usize * 1024,
        "expected <= {target_kb} KB, got {} bytes",
        encoded_mid.bytes.len()
    );
    assert!(encoded_mid.warnings.is_empty());
}

#[test]
fn strip_sensitive_removes_gps_and_preserves_orientation_reset() {
    let dir = unique_temp_dir("exif_policy");
    let src = dir.join("oriented_gps.jpg");

    // Create a landscape 120x80 image and attach Orientation=6 (rotate 90 CW) + GPS + Make.
    let img = ImageBuffer::from_fn(120, 80, |x, _| Rgb([x as u8, 80, 160]));
    img.save(&src).expect("save base jpeg");

    let mut md = LittleMetadata::new();
    md.set_tag(ExifTag::Make("TestCam".into()));
    md.set_tag(ExifTag::Orientation(vec![6]));
    md.set_tag(ExifTag::GPSLatitudeRef("N".into()));
    md.write_to_file(&src).expect("write exif");

    let loaded = load_photo(&src, true).expect("load oriented");
    assert_eq!(
        (loaded.image.width(), loaded.image.height()),
        (80, 120),
        "Orientation=6 should transpose 120x80 to 80x120"
    );

    let style = builtin_style("minimal-white").expect("style");
    let profile = ProfileBody {
        meta: None,
        target: TargetConfig::Social(SocialTarget {
            aspect: Aspect::Photo,
            max_long_edge_px: 1024,
            max_file_size_kb: None,
            min_quality: 75,
        }),
        color: ColorConfig {
            icc_policy: Some(IccPolicy::Srgb),
            icc_profile_path: None,
        },
        metadata: MetadataConfig {
            auto_orient: true,
            exif_policy: Some(ExifPolicy::StripSensitive),
        },
        export: ExportConfig {
            format: ExportFormat::Jpeg,
            quality: 95,
            write_dpi: Some(false),
        },
    };

    let out = dir.join("sanitized.jpeg");
    let report = render_single(&src, &out, &style, &profile, true).expect("render sanitized");
    let out_meta = read_photo_metadata(&report.output);
    assert_eq!(out_meta.orientation, 1, "orientation must be reset to 1");
    assert_eq!(out_meta.make.as_deref(), Some("TestCam"));

    let out_exif = LittleMetadata::new_from_path(&report.output).expect("read little_exif");
    assert!(
        out_exif
            .get_tag(&ExifTag::GPSLatitudeRef(String::new()))
            .next()
            .is_none(),
        "GPSLatitudeRef must be stripped"
    );

    let _ = fs::remove_dir_all(dir);
}

#[test]
fn renders_blurred_poster_with_shadow_and_transforms_icc_to_srgb() {
    let photo = RgbaImage::from_fn(240, 160, |x, y| {
        Rgba([(x % 256) as u8, (y % 256) as u8, 200, 255])
    });
    let style = builtin_style("blurred-poster").expect("blurred-poster");
    let profile = builtin_profile("video-4k-16x9").expect("video");
    let mut small_video = profile.clone();
    small_video.target = TargetConfig::Video(VideoTarget {
        width_px: 640,
        height_px: 360,
        allow_upscale: false,
    });

    let layout = solve_layout(photo.width(), photo.height(), &style, &small_video).expect("layout");
    let canvas = render_frame_rgba(&photo, &style, &layout).expect("render frame");
    assert_eq!((canvas.width(), canvas.height()), (640, 360));
    // Border pixel should contain blurred photo colors rather than default pure black.
    let corner = canvas.get_pixel(4, 4);
    assert!(corner[0] > 0 || corner[1] > 0 || corner[2] > 0);

    let p3_bytes = ColorProfile::new_display_p3().encode().expect("encode p3");
    let mut pixels = vec![255u8, 0, 0, 255];
    let out_icc = process_icc_rgba8(&mut pixels, 1, 1, Some(&p3_bytes), IccPolicy::Srgb, None)
        .expect("icc transform");
    assert!(out_icc.is_some());
    assert_eq!(pixels[3], 255);
}

#[test]
fn render_preview_returns_scaled_png_and_element_boxes() {
    let fixture = fixture_exif_path();
    let style = builtin_style("gallery-bottom-bar").expect("style");
    let profile = builtin_profile("print-4x6-300dpi").expect("print");
    let options = RenderOptions::default();

    let preview = render_preview(&fixture, &style, &profile, &options, 600).expect("preview");
    assert!(preview.preview_width.max(preview.preview_height) <= 600);
    assert_eq!(preview.full_layout.canvas_width, 1800);
    assert_eq!(preview.full_layout.canvas_height, 1200);
    assert!(preview.metadata.has_exif);
    assert!(!preview.element_boxes.is_empty());

    let decoded = image::load_from_memory(&preview.png_bytes).expect("decode preview png");
    assert_eq!(decoded.width(), preview.preview_width);
    assert_eq!(decoded.height(), preview.preview_height);
}

#[test]
fn run_batch_cancellable_emits_progress_and_respects_cancel() {
    let fixture = fixture_exif_path();
    let style = builtin_style("minimal-white").expect("style");
    let profiles = vec![(
        "social-2048-srgb".to_string(),
        builtin_profile("social-2048-srgb").expect("social"),
    )];
    let options = RenderOptions {
        overwrite: true,
        ..RenderOptions::default()
    };

    // Normal run
    let dir = unique_temp_dir("batch_progress");
    let events = Mutex::new(Vec::new());
    let cancel = AtomicBool::new(false);
    let results = run_batch_cancellable(
        std::slice::from_ref(&fixture),
        &dir,
        &style,
        &profiles,
        "{stem}_{profile}",
        &options,
        &cancel,
        |ev| events.lock().unwrap().push(ev),
    );
    assert_eq!(results.len(), 1);
    assert!(results[0].ok);
    let recorded = events.into_inner().unwrap();
    assert!(recorded.len() >= 2);
    assert_eq!(recorded.last().unwrap().completed, 1);
    assert_eq!(recorded.last().unwrap().succeeded, 1);
    assert!(!recorded.last().unwrap().cancelled);
    assert!(results[0].output.is_file());
    let _ = fs::remove_dir_all(dir);

    // Pre-cancelled run writes nothing
    let cancel_dir = unique_temp_dir("batch_cancelled");
    let cancel_events = Mutex::new(Vec::new());
    let cancelled_flag = AtomicBool::new(true);
    let cancelled_results = run_batch_cancellable(
        &[fixture],
        &cancel_dir,
        &style,
        &profiles,
        "{stem}_{profile}",
        &options,
        &cancelled_flag,
        |ev| cancel_events.lock().unwrap().push(ev),
    );
    assert!(cancelled_results.is_empty());
    let rec = cancel_events.into_inner().unwrap();
    assert!(rec.last().unwrap().cancelled);
    assert_eq!(fs::read_dir(&cancel_dir).unwrap().count(), 0);
    let _ = fs::remove_dir_all(cancel_dir);
}
