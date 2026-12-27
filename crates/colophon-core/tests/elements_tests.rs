use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use colophon_core::{
    builtin_profile, builtin_style, interpolate_template, render_elements_rgba,
    render_single_with_options, solve_layout, Anchor, BackgroundConfig, Color, DividerElement,
    DividerOrientation, ElementConfig, FrameConfig, LayoutZone, Length, LogoElement, LogoFallback,
    MissingFieldPolicy, Offset2D, PaddingConfig, PhotoConfig, PhotoFit, PhotoMetadata,
    RenderOptions, SolidBackground, StyleBody, TextAlign, TextElement, TextShadowConfig,
    WarningCode,
};
use image::{Rgba, RgbaImage};

fn fixture_exif_path() -> PathBuf {
    Path::new(env!("CARGO_MANIFEST_DIR")).join("../../tests/fixtures/sample_exif.jpg")
}

fn unique_temp_dir(name: &str) -> PathBuf {
    let nanos = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_nanos();
    let dir = std::env::temp_dir().join(format!("colophon_elements_{name}_{nanos}"));
    fs::create_dir_all(&dir).expect("create temp dir");
    dir
}

#[test]
fn interpolate_template_omits_missing_fields_and_supports_custom_vars() {
    let meta = PhotoMetadata {
        make: Some("Canon".into()),
        model: Some("EOS R5".into()),
        focal_length_35mm: Some("35mm".into()),
        aperture: Some("f/2".into()),
        shutter_speed: None,
        iso: None,
        date: Some("2026-12-27".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };
    let mut custom = BTreeMap::new();
    custom.insert("title".into(), "Kyoto Autumn".into());

    let out = interpolate_template(
        "{custom.title}\n{focal_length_35mm}  {aperture}  {shutter_speed}  ISO {iso}\n{lens}",
        &meta,
        &custom,
        MissingFieldPolicy::Omit,
        "",
    );
    assert_eq!(out.text, "Kyoto Autumn\n35mm  f/2");
    assert!(!out.text.contains("Not Found"));
    assert!(!out.text.contains("ISO"));
    assert!(out.missing_fields.contains(&"shutter_speed".into()));
    assert!(out.missing_fields.contains(&"iso".into()));
    assert!(out.missing_fields.contains(&"lens".into()));

    let placeholder_out = interpolate_template(
        "Lens: {lens}",
        &meta,
        &custom,
        MissingFieldPolicy::Placeholder,
        "—",
    );
    assert_eq!(placeholder_out.text, "Lens: —");
}

#[test]
fn renders_gallery_bottom_bar_elements_onto_white_mat() {
    let fixture = fixture_exif_path();
    let dir = unique_temp_dir("gallery_bar");
    let out = dir.join("gallery.jpeg");

    let style = builtin_style("gallery-bottom-bar").expect("style");
    let profile = builtin_profile("print-4x6-300dpi").expect("profile");
    let report = render_single_with_options(
        &fixture,
        &out,
        &style,
        &profile,
        &RenderOptions {
            overwrite: true,
            ..RenderOptions::default()
        },
    )
    .expect("render gallery");

    let decoded = image::open(&report.output).expect("decode").to_rgba8();
    let bar = report.layout.bottom_bar;
    let mut non_white_pixels = 0usize;
    for y in (bar.y as u32)..(bar.y as u32 + bar.height) {
        for x in 0..bar.width {
            let p = decoded.get_pixel(x, y);
            if p[0] < 245 || p[1] < 245 || p[2] < 245 {
                non_white_pixels += 1;
            }
        }
    }
    assert!(
        non_white_pixels > 50,
        "expected text and divider pixels in bottom bar, got {non_white_pixels}"
    );

    let _ = fs::remove_dir_all(dir);
}

#[test]
fn renders_auto_exif_svg_logo_with_tint_and_handles_fallback() {
    let dir = unique_temp_dir("svg_logo");
    let svg_path = dir.join("canon.svg");
    fs::write(
        &svg_path,
        r##"<svg xmlns="http://www.w3.org/2000/svg" width="100" height="40" viewBox="0 0 100 40">
  <rect x="0" y="0" width="100" height="40" fill="#000000"/>
</svg>"##,
    )
    .expect("write svg");

    let style = StyleBody {
        meta: None,
        frame: FrameConfig {
            padding: PaddingConfig {
                top: Length::px(20.0),
                right: Length::px(20.0),
                bottom: Length::px(80.0),
                left: Length::px(20.0),
            },
            photo_fit: PhotoFit::Contain,
        },
        background: BackgroundConfig::Solid(SolidBackground {
            color: Color::new("#FFFFFF"),
        }),
        photo: PhotoConfig::default(),
        elements: vec![
            ElementConfig::Logo(LogoElement {
                id: Some("brand".into()),
                zone: LayoutZone::BottomBar,
                anchor: Anchor::Center,
                offset: Offset2D::default(),
                source: "auto_exif_make".into(),
                height: Length::px(40.0),
                tint: Some(Color::new("#C84B31")),
                fallback: LogoFallback::Omit,
            }),
            ElementConfig::Divider(DividerElement {
                id: Some("div".into()),
                zone: LayoutZone::BottomBar,
                anchor: Anchor::CenterLeft,
                offset: Offset2D {
                    x: Length::px(20.0),
                    y: Length::px(0.0),
                },
                orientation: DividerOrientation::Vertical,
                length: Length::px(30.0),
                thickness: Length::px(2.0),
                color: Color::new("#333333"),
            }),
        ],
    };

    let profile = builtin_profile("video-4k-16x9").expect("video");
    let mut small = profile.clone();
    small.target = colophon_core::TargetConfig::Video(colophon_core::VideoTarget {
        width_px: 400,
        height_px: 300,
        allow_upscale: false,
    });

    let layout = solve_layout(200, 150, &style, &small).expect("layout");
    let mut canvas = RgbaImage::from_pixel(400, 300, Rgba([255, 255, 255, 255]));
    let meta = PhotoMetadata {
        make: Some("Canon Inc.".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };

    let warnings = render_elements_rgba(
        &mut canvas,
        &style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[dir.clone()],
    )
    .expect("render elements");
    assert!(warnings.is_empty());

    // Center of bottom bar should be tinted terracotta #C84B31.
    let center_x = layout.bottom_bar.width / 2;
    let center_y = layout.bottom_bar.y as u32 + layout.bottom_bar.height / 2;
    let px = canvas.get_pixel(center_x, center_y);
    assert_eq!([px[0], px[1], px[2]], [0xC8, 0x4B, 0x31]);

    // Missing brand with Omit produces LogoNotFound warning; Error returns Err.
    let unknown_meta = PhotoMetadata {
        make: Some("UnknownBrand".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };
    let omit_warnings = render_elements_rgba(
        &mut canvas,
        &style,
        &layout,
        &unknown_meta,
        &BTreeMap::new(),
        &[dir.clone()],
    )
    .expect("omit missing logo");
    assert!(omit_warnings
        .iter()
        .any(|w| matches!(w.code, WarningCode::LogoNotFound { .. })));

    let mut err_style = style.clone();
    if let ElementConfig::Logo(ref mut l) = err_style.elements[0] {
        l.fallback = LogoFallback::Error;
    }
    assert!(render_elements_rgba(
        &mut canvas,
        &err_style,
        &layout,
        &unknown_meta,
        &BTreeMap::new(),
        &[dir.clone()],
    )
    .is_err());

    let _ = fs::remove_dir_all(dir);
}

#[test]
fn renders_multiline_centered_text_with_shadow() {
    let style = StyleBody {
        meta: None,
        frame: FrameConfig {
            padding: PaddingConfig {
                top: Length::px(10.0),
                right: Length::px(10.0),
                bottom: Length::px(120.0),
                left: Length::px(10.0),
            },
            photo_fit: PhotoFit::Contain,
        },
        background: BackgroundConfig::Solid(SolidBackground {
            color: Color::new("#FFFFFF"),
        }),
        photo: PhotoConfig::default(),
        elements: vec![ElementConfig::Text(TextElement {
            id: Some("caption".into()),
            zone: LayoutZone::BottomBar,
            anchor: Anchor::Center,
            offset: Offset2D::default(),
            template: "{custom.title}\n2026-12-27".into(),
            missing_field_policy: MissingFieldPolicy::Omit,
            placeholder: String::new(),
            font_family: "sans-serif".into(),
            font_weight: 600,
            font_size: Length::px(24.0),
            color: Color::new("#111111"),
            align: TextAlign::Center,
            line_height: 1.4,
            letter_spacing: Length::px(0.0),
            shadow: Some(TextShadowConfig {
                offset_x: Length::px(2.0),
                offset_y: Length::px(2.0),
                blur_radius: Length::px(3.0),
                color: Color::new("#00000080"),
            }),
        })],
    };
    let mut profile = builtin_profile("video-4k-16x9").expect("video");
    profile.target = colophon_core::TargetConfig::Video(colophon_core::VideoTarget {
        width_px: 500,
        height_px: 300,
        allow_upscale: false,
    });
    let layout = solve_layout(300, 150, &style, &profile).expect("layout");
    let mut canvas = RgbaImage::from_pixel(500, 300, Rgba([255, 255, 255, 255]));
    let mut custom = BTreeMap::new();
    custom.insert("title".into(), "Laxpud Colophon".into());

    let warnings = render_elements_rgba(
        &mut canvas,
        &style,
        &layout,
        &PhotoMetadata::default(),
        &custom,
        &[],
    )
    .expect("render text");
    assert!(warnings.is_empty());

    let bar = layout.bottom_bar;
    let drawn = (bar.y as u32..bar.y as u32 + bar.height)
        .flat_map(|y| (0..bar.width).map(move |x| (x, y)))
        .filter(|&(x, y)| {
            let p = canvas.get_pixel(x, y);
            p[0] < 245 || p[1] < 245 || p[2] < 245
        })
        .count();
    assert!(drawn > 100, "expected drawn text pixels, got {drawn}");
}
