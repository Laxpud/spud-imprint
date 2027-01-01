use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use colophon_core::{
    builtin_profile, builtin_style, interpolate_template, render_elements_rgba,
    render_elements_rgba_with_bounds, render_single_with_options, solve_layout, Anchor,
    BackgroundConfig, Color, DividerElement, DividerOrientation, ElementConfig, FrameConfig,
    LayoutZone, Length, LogoElement, LogoFallback, MissingFieldPolicy, Offset2D, PaddingConfig,
    PhotoConfig, PhotoFit, PhotoMetadata, RenderOptions, SolidBackground, StyleBody, TextAlign,
    TextBackdropConfig, TextContrastMode, TextElement, TextShadowConfig, TextStrokeConfig,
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
        std::slice::from_ref(&dir),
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
        std::slice::from_ref(&dir),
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
        std::slice::from_ref(&dir),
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
            auto_contrast: false,
            contrast_mode: TextContrastMode::Off,
            backdrop: None,
            stroke: None,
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

#[test]
fn interpolate_template_supports_date_format_specifiers() {
    let meta = PhotoMetadata {
        date: Some("2026-12-27".into()),
        datetime: Some("2026:12:27 19:38:12".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };
    let custom = BTreeMap::new();

    let cases = [
        ("{date}", "2026-12-27"),
        ("{date:%Y.%m.%d}", "2026.12.27"),
        ("{date:%b %d, %Y}", "Dec 27, 2026"),
        ("{date:%^b %d, %Y}", "DEC 27, 2026"),
        ("{date:%Y / %m / %d}", "2026 / 12 / 27"),
        ("{date:%Y年%m月%d日}", "2026年12月27日"),
        ("{date:100%% %Y}", "100% 2026"),
        ("{datetime:%Y.%m.%d %H:%M}", "2026.12.27 19:38"),
    ];
    for (tpl, expected) in cases {
        let out = interpolate_template(tpl, &meta, &custom, MissingFieldPolicy::Omit, "");
        assert_eq!(out.text, expected, "template: {tpl}");
        assert!(out.missing_fields.is_empty(), "template: {tpl}");
    }

    let single_digit = PhotoMetadata {
        date: Some("2026-01-05".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };
    let out = interpolate_template(
        "{date:%Y.%-m.%-d}",
        &single_digit,
        &custom,
        MissingFieldPolicy::Omit,
        "",
    );
    assert_eq!(out.text, "2026.1.5");

    let missing = PhotoMetadata::default();
    let miss_out = interpolate_template(
        "{date:%Y.%m.%d}",
        &missing,
        &custom,
        MissingFieldPolicy::Omit,
        "",
    );
    assert_eq!(miss_out.text, "");
    assert_eq!(miss_out.missing_fields, vec!["date".to_string()]);
}

#[test]
fn renders_kp108in_postcard_preset_landscape_portrait_and_missing_exif() {
    let style = builtin_style("postcard-date-overlay").expect("postcard style");
    let profile = builtin_profile("print-canon-kp108in-300dpi").expect("kp108in profile");

    // Landscape 3:2 -> 1748x1181 canvas with 6.5% bleed-compensated border (~77 px).
    let landscape_layout = solve_layout(3000, 2000, &style, &profile).expect("landscape layout");
    assert_eq!(landscape_layout.canvas_width, 1748);
    assert_eq!(landscape_layout.canvas_height, 1181);
    assert_eq!(landscape_layout.top_bar.height, 77);
    assert_eq!(landscape_layout.bottom_bar.height, 77);
    assert_eq!(landscape_layout.left_bar.width, 77);
    assert_eq!(landscape_layout.right_bar.width, 77);

    // Portrait 2:3 -> auto-oriented to 1181x1748 canvas with 6.5% border (77 px).
    let portrait_layout = solve_layout(2000, 3000, &style, &profile).expect("portrait layout");
    assert_eq!(portrait_layout.canvas_width, 1181);
    assert_eq!(portrait_layout.canvas_height, 1748);
    assert_eq!(portrait_layout.top_bar.height, 77);
    assert_eq!(portrait_layout.bottom_bar.height, 77);
    assert_eq!(portrait_layout.left_bar.width, 77);
    assert_eq!(portrait_layout.right_bar.width, 77);

    // Render date overlay onto a dark photo canvas and verify Noto Serif shaping & EM letter spacing.
    let mut canvas = RgbaImage::from_pixel(
        landscape_layout.canvas_width,
        landscape_layout.canvas_height,
        Rgba([255, 255, 255, 255]),
    );
    let pr = landscape_layout.photo_rect;
    for y in pr.y as u32..(pr.y as u32 + pr.height) {
        for x in pr.x as u32..(pr.x as u32 + pr.width) {
            canvas.put_pixel(x, y, Rgba([24, 30, 38, 255]));
        }
    }
    let meta = PhotoMetadata {
        date: Some("2026-12-27".into()),
        datetime: Some("2026:12:27 19:38:12".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };
    let (warnings, boxes) = render_elements_rgba_with_bounds(
        &mut canvas,
        &style,
        &landscape_layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render date overlay");
    assert!(warnings.is_empty(), "unexpected warnings: {warnings:?}");
    assert_eq!(boxes.len(), 1);
    let rect = boxes[0].rect;
    assert!(
        rect.width >= 80 && rect.width <= 350,
        "expected sane date bounding box width (EM letter-spacing), got {rect:?}"
    );
    assert!(rect.y >= pr.y && rect.y + rect.height as i32 <= pr.y + pr.height as i32);

    // White border edge pixel must remain white.
    assert_eq!(canvas.get_pixel(5, 5), &Rgba([255, 255, 255, 255]));

    // Missing EXIF date emits MissingExifFields("date") and skips drawing.
    let (miss_warnings, miss_boxes) = render_elements_rgba_with_bounds(
        &mut canvas,
        &style,
        &landscape_layout,
        &PhotoMetadata::default(),
        &BTreeMap::new(),
        &[],
    )
    .expect("render missing exif");
    assert!(miss_boxes.is_empty());
    assert!(miss_warnings.iter().any(|w| matches!(
        &w.code,
        WarningCode::MissingExifFields { fields, .. } if fields == &vec!["date".to_string()]
    )));
}

#[test]
fn auto_contrast_switches_light_text_to_dark_on_bright_background() {
    let mut style = builtin_style("postcard-date-overlay").expect("postcard style");
    if let ElementConfig::Text(ref mut el) = style.elements[0] {
        el.backdrop = None;
        el.contrast_mode = TextContrastMode::Block;
    }
    let profile = builtin_profile("print-canon-kp108in-300dpi").expect("kp108in profile");
    let layout = solve_layout(3000, 2000, &style, &profile).expect("landscape layout");
    let meta = PhotoMetadata {
        date: Some("2026-04-30".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };

    // Bright photo region -> warm white text adapts to dark charcoal.
    let mut bright = RgbaImage::from_pixel(
        layout.canvas_width,
        layout.canvas_height,
        Rgba([248, 248, 248, 255]),
    );
    let (_, bright_boxes) = render_elements_rgba_with_bounds(
        &mut bright,
        &style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render bright");
    let br = bright_boxes[0].rect;
    let mut dark_glyph_pixels = 0usize;
    for y in br.y as u32..(br.y as u32 + br.height) {
        for x in br.x as u32..(br.x as u32 + br.width) {
            let p = bright.get_pixel(x, y);
            if p[0] < 90 && p[1] < 90 && p[2] < 90 {
                dark_glyph_pixels += 1;
            }
        }
    }
    assert!(
        dark_glyph_pixels > 50,
        "expected dark adapted glyphs on bright sky background, got {dark_glyph_pixels}"
    );

    // Dark photo region -> stays warm white.
    let mut dark = RgbaImage::from_pixel(
        layout.canvas_width,
        layout.canvas_height,
        Rgba([24, 30, 38, 255]),
    );
    let (_, dark_boxes) = render_elements_rgba_with_bounds(
        &mut dark,
        &style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render dark");
    let dr = dark_boxes[0].rect;
    let mut light_glyph_pixels = 0usize;
    for y in dr.y as u32..(dr.y as u32 + dr.height) {
        for x in dr.x as u32..(dr.x as u32 + dr.width) {
            let p = dark.get_pixel(x, y);
            if p[0] > 200 && p[1] > 200 && p[2] > 200 {
                light_glyph_pixels += 1;
            }
        }
    }
    assert!(
        light_glyph_pixels > 50,
        "expected light glyphs on dark background, got {light_glyph_pixels}"
    );
}

#[test]
fn feathered_backdrop_outline_and_per_char_contrast_handle_split_background() {
    let base_style = builtin_style("postcard-date-overlay").expect("postcard style");
    let profile = builtin_profile("print-canon-kp108in-300dpi").expect("kp108in profile");
    let layout = solve_layout(3000, 2000, &base_style, &profile).expect("layout");
    let meta = PhotoMetadata {
        date: Some("2026-04-30".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };

    let make_split = || {
        let mut img = RgbaImage::new(layout.canvas_width, layout.canvas_height);
        let mid_x = layout.canvas_width / 2;
        for y in 0..layout.canvas_height {
            for x in 0..layout.canvas_width {
                let color = if x < mid_x {
                    Rgba([250, 250, 250, 255])
                } else {
                    Rgba([24, 42, 30, 255])
                };
                img.put_pixel(x, y, color);
            }
        }
        img
    };

    // 1. Feathered scrim gently darkens the bright side right behind text while leaving far sky white.
    let mut scrim_style = base_style.clone();
    if let ElementConfig::Text(ref mut el) = scrim_style.elements[0] {
        el.backdrop = Some(TextBackdropConfig {
            padding_x: Length::ratio(0.024),
            padding_y: Length::ratio(0.012),
            blur_radius: Length::ratio(0.022),
            color: Color::new("#00000073"),
        });
    }
    let mut scrim_canvas = make_split();
    let (_, scrim_boxes) = render_elements_rgba_with_bounds(
        &mut scrim_canvas,
        &scrim_style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render scrim");
    let sr = scrim_boxes[0].rect;
    let mut darkened_left = 0usize;
    for y in sr.y as u32..(sr.y as u32 + sr.height) {
        for x in sr.x as u32..(sr.x as u32 + sr.width / 2) {
            let p = scrim_canvas.get_pixel(x, y);
            if p[0] < 215 && p[1] < 215 && p[2] < 215 {
                darkened_left += 1;
            }
        }
    }
    assert!(
        darkened_left > 50,
        "expected feathered scrim darkening behind text on white half, got {darkened_left}"
    );
    assert_eq!(scrim_canvas.get_pixel(100, 100), &Rgba([250, 250, 250, 255]));

    // 2. Per-char auto-contrast draws dark glyphs on bright left half AND light glyphs on dark right half.
    let mut per_char_style = base_style.clone();
    if let ElementConfig::Text(ref mut el) = per_char_style.elements[0] {
        el.backdrop = None;
        el.shadow = None;
        el.contrast_mode = TextContrastMode::PerChar;
    }
    let mut per_char_canvas = make_split();
    let (_, pc_boxes) = render_elements_rgba_with_bounds(
        &mut per_char_canvas,
        &per_char_style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render per_char");
    let pr = pc_boxes[0].rect;
    let mid_x = layout.canvas_width / 2;
    let mut dark_left = 0usize;
    let mut light_right = 0usize;
    for y in pr.y as u32..(pr.y as u32 + pr.height) {
        for x in pr.x as u32..(pr.x as u32 + pr.width) {
            let p = per_char_canvas.get_pixel(x, y);
            if x < mid_x && p[0] < 90 && p[1] < 90 && p[2] < 90 {
                dark_left += 1;
            }
            if x >= mid_x && p[0] > 200 && p[1] > 200 && p[2] > 200 {
                light_right += 1;
            }
        }
    }
    assert!(
        dark_left > 20 && light_right > 20,
        "expected dark left ({dark_left}) and light right ({light_right}) glyphs in per_char mode"
    );

    // 3. Outline stroke produces dark border pixels around light text on pure white.
    let mut outline_style = base_style.clone();
    if let ElementConfig::Text(ref mut el) = outline_style.elements[0] {
        el.backdrop = None;
        el.shadow = None;
        el.contrast_mode = TextContrastMode::Off;
        el.stroke = Some(TextStrokeConfig {
            width: Length::ratio(0.0015),
            blur_radius: Length::px(0.0),
            color: Color::new("#000000B8"),
        });
    }
    let mut white_canvas = RgbaImage::from_pixel(
        layout.canvas_width,
        layout.canvas_height,
        Rgba([255, 255, 255, 255]),
    );
    let (_, ol_boxes) = render_elements_rgba_with_bounds(
        &mut white_canvas,
        &outline_style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render outline");
    let or = ol_boxes[0].rect;
    let mut dark_outline = 0usize;
    for y in or.y as u32..(or.y as u32 + or.height) {
        for x in or.x as u32..(or.x as u32 + or.width) {
            let p = white_canvas.get_pixel(x, y);
            if p[0] < 130 && p[1] < 130 && p[2] < 130 {
                dark_outline += 1;
            }
        }
    }
    assert!(
        dark_outline > 50,
        "expected dark outline pixels on white canvas, got {dark_outline}"
    );

    // 4. Glyph-contour halo feathers around strokes tightly without staining distant white sky.
    let mut halo_style = base_style.clone();
    if let ElementConfig::Text(ref mut el) = halo_style.elements[0] {
        el.backdrop = None;
        el.shadow = None;
        el.contrast_mode = TextContrastMode::Off;
        el.stroke = Some(TextStrokeConfig {
            width: Length::ratio(0.0012),
            blur_radius: Length::ratio(0.0026),
            color: Color::new("#000000B3"),
        });
    }
    let mut halo_canvas = RgbaImage::from_pixel(
        layout.canvas_width,
        layout.canvas_height,
        Rgba([255, 255, 255, 255]),
    );
    let (_, halo_boxes) = render_elements_rgba_with_bounds(
        &mut halo_canvas,
        &halo_style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render glyph halo");
    let hr = halo_boxes[0].rect;
    let mut halo_dark = 0usize;
    for y in hr.y as u32..(hr.y as u32 + hr.height) {
        for x in hr.x as u32..(hr.x as u32 + hr.width) {
            let p = halo_canvas.get_pixel(x, y);
            if p[0] < 200 && p[1] < 200 && p[2] < 200 {
                halo_dark += 1;
            }
        }
    }
    assert!(
        halo_dark > 50,
        "expected contour halo pixels hugging glyphs on white canvas, got {halo_dark}"
    );
    let above_y = (hr.y - 20).max(0) as u32;
    let above_px = halo_canvas.get_pixel((hr.x + hr.width as i32 / 2) as u32, above_y);
    assert!(
        above_px[0] > 250 && above_px[1] > 250 && above_px[2] > 250,
        "expected clean white sky 20px above tight glyph halo, got {above_px:?}"
    );
}

#[test]
fn photo_zone_anchors_inside_actual_photo_rect_for_square_photo() {
    let mut style = builtin_style("postcard-date-overlay").expect("postcard style");
    if let ElementConfig::Text(ref mut el) = style.elements[0] {
        el.zone = LayoutZone::Photo;
        el.anchor = Anchor::BottomRight;
        el.offset = Offset2D {
            x: Length::ratio(-0.045),
            y: Length::ratio(-0.050),
        };
    }
    let profile = builtin_profile("print-canon-kp108in-300dpi").expect("kp108in profile");
    // 1:1 photo on 1748x1181 landscape postcard leaves wide left/right white margins.
    let layout = solve_layout(2000, 2000, &style, &profile).expect("square layout");
    let pr = layout.photo_rect;
    assert!(
        pr.x + (pr.width as i32) < layout.canvas_width as i32 - 200,
        "expected wide right margin around square photo, got {pr:?}"
    );

    let mut canvas = RgbaImage::from_pixel(
        layout.canvas_width,
        layout.canvas_height,
        Rgba([255, 255, 255, 255]),
    );
    let meta = PhotoMetadata {
        date: Some("2026-04-30".into()),
        has_exif: true,
        ..PhotoMetadata::default()
    };
    let (_, boxes) = render_elements_rgba_with_bounds(
        &mut canvas,
        &style,
        &layout,
        &meta,
        &BTreeMap::new(),
        &[],
    )
    .expect("render photo zone");
    assert_eq!(boxes.len(), 1);
    let rect = boxes[0].rect;
    assert_eq!(boxes[0].zone, LayoutZone::Photo);
    assert_eq!(boxes[0].zone_rect, pr);
    assert!(
        rect.x >= pr.x && rect.x + rect.width as i32 <= pr.x + pr.width as i32,
        "expected date box horizontally inside photo_rect {pr:?}, got {rect:?}"
    );
    assert!(
        rect.y >= pr.y && rect.y + rect.height as i32 <= pr.y + pr.height as i32,
        "expected date box vertically inside photo_rect {pr:?}, got {rect:?}"
    );
}
