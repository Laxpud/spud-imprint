use std::path::Path;

use colophon_core::{
    builtin_profile, builtin_style, load_document_from_path, parse_json_document,
    parse_toml_document, solve_layout, to_json_string, to_toml_string, validate_document,
    validate_pair, Anchor, Color, ConfigDocument, ElementConfig, LayoutZone, Length, Offset2D,
    TargetConfig, TextAlign, TextContrastMode, TextStrokeConfig, WarningCode,
};

const SPEC_PRINT_PROFILE_TOML: &str = r#"
schema_version = 2
kind = "profile"

[meta]
id = "print-4x6-300dpi"
name = "6寸相纸 300 DPI"

[target]
mode = "print"
width_mm = 152.4
height_mm = 101.6
auto_orient = true
dpi = 300
min_effective_dpi = 240
allow_upscale = false

[color]
icc_policy = "preserve"

[metadata]
auto_orient = true
exif_policy = "preserve_all"

[export]
format = "jpeg"
quality = 98
write_dpi = true
"#;

const SPEC_GALLERY_STYLE_TOML: &str = r##"
schema_version = 2
kind = "style"

[meta]
id = "gallery-bottom-bar"
name = "画廊白底栏"

[frame]
photo_fit = "contain"

[frame.padding]
top = { unit = "ratio", value = 0.04 }
right = { unit = "ratio", value = 0.04 }
left = { unit = "ratio", value = 0.04 }
bottom = { unit = "ratio", value = 0.14 }

[background]
kind = "solid"
color = "#FFFFFF"

[photo]
corner_radius = { unit = "px", value = 0 }

[photo.shadow]
enabled = false

[[elements]]
id = "camera_info"
kind = "text"
zone = "bottom_bar"
anchor = "center_left"
offset = { x = { unit = "ratio", value = 0.04 }, y = { unit = "px", value = 0 } }
template = "{make} {model}\n{lens}"
missing_field_policy = "omit"
font_family = "sans-serif"
font_weight = 600
font_size = { unit = "ratio", value = 0.022 }
color = "#1F2329"
align = "left"
line_height = 1.35

[[elements]]
id = "brand_logo"
kind = "logo"
zone = "bottom_bar"
anchor = "center_right"
offset = { x = { unit = "ratio", value = -0.26 }, y = { unit = "px", value = 0 } }
source = "auto_exif_make"
height = { unit = "ratio", value = 0.032 }
fallback = "omit"

[[elements]]
id = "bar_divider"
kind = "divider"
zone = "bottom_bar"
anchor = "center_right"
offset = { x = { unit = "ratio", value = -0.24 }, y = { unit = "px", value = 0 } }
orientation = "vertical"
length = { unit = "ratio", value = 0.055 }
thickness = { unit = "ratio", value = 0.0015 }
color = "#D0D7DE"

[[elements]]
id = "exposure_info"
kind = "text"
zone = "bottom_bar"
anchor = "center_right"
offset = { x = { unit = "ratio", value = -0.04 }, y = { unit = "px", value = 0 } }
template = "{focal_length_35mm}  {aperture}  {shutter_speed}  ISO {iso}\n{date}"
missing_field_policy = "omit"
font_family = "sans-serif"
font_weight = 400
font_size = { unit = "ratio", value = 0.018 }
color = "#57606A"
align = "right"
line_height = 1.4
"##;

const SPEC_JOB_TOML: &str = r#"
schema_version = 2
kind = "job"
style = "gallery-bottom-bar"
profiles = ["print-4x6-300dpi", "social-2048-srgb"]

[io]
input = "./local/real-tests/input"
output = "./local/real-tests/output"
filename_template = "{stem}_{profile}"
overwrite = false
"#;

#[test]
fn parses_and_validates_all_spec_examples() {
    let profile_doc = parse_toml_document(SPEC_PRINT_PROFILE_TOML).expect("parse profile");
    validate_document(&profile_doc).expect("validate profile");

    let style_doc = parse_toml_document(SPEC_GALLERY_STYLE_TOML).expect("parse style");
    validate_document(&style_doc).expect("validate style");

    let job_doc = parse_toml_document(SPEC_JOB_TOML).expect("parse job");
    validate_document(&job_doc).expect("validate job");

    if let (ConfigDocument::Style(s), ConfigDocument::Profile(p)) = (&style_doc, &profile_doc) {
        validate_pair(&s.body(), &p.body()).expect("pair validation");
    } else {
        panic!("unexpected document variants");
    }
}

#[test]
fn toml_and_json_roundtrip_match() {
    let style_doc = parse_toml_document(SPEC_GALLERY_STYLE_TOML).expect("parse style");
    let json = to_json_string(&style_doc).expect("serialize json");
    let from_json = parse_json_document(&json).expect("parse json");
    assert_eq!(style_doc, from_json);

    let back_to_toml = to_toml_string(&from_json).expect("serialize toml");
    let reparsed = parse_toml_document(&back_to_toml).expect("reparse toml");
    assert_eq!(style_doc, reparsed);
}

#[test]
fn rejects_unknown_fields_strictly() {
    let bad = format!("{SPEC_PRINT_PROFILE_TOML}\nunknown_key = true\n");
    let err = parse_toml_document(&bad).expect_err("must reject unknown top-level field");
    assert!(
        err.to_string().contains("unknown field"),
        "unexpected error: {err}"
    );

    let bad_nested = SPEC_PRINT_PROFILE_TOML.replace("dpi = 300", "dpi = 300\ndpi_typo = 1");
    let err = parse_toml_document(&bad_nested).expect_err("must reject unknown nested field");
    assert!(
        err.to_string().contains("unknown field"),
        "unexpected error: {err}"
    );
}

#[test]
fn rejects_physical_units_in_non_print_modes() {
    let mut style = builtin_style("minimal-white").expect("builtin style");
    style.frame.padding.bottom = Length::mm(10.0);

    let print_profile = builtin_profile("print-4x6-300dpi").expect("print profile");
    validate_pair(&style, &print_profile).expect("mm allowed in print mode");

    let social_profile = builtin_profile("social-2048-srgb").expect("social profile");
    let err = validate_pair(&style, &social_profile).expect_err("mm must fail in social mode");
    assert!(err.to_string().contains("only allowed in print mode"));

    style.frame.padding.bottom = Length::pt(12.0);
    let video_profile = builtin_profile("video-4k-16x9").expect("video profile");
    let err = validate_pair(&style, &video_profile).expect_err("pt must fail in video mode");
    assert!(err.to_string().contains("only allowed in print mode"));
}

#[test]
fn solves_print_layout_auto_orient_and_low_dpi_warning() {
    let style = builtin_style("gallery-bottom-bar").expect("style");
    let profile = builtin_profile("print-4x6-300dpi").expect("profile");

    // Landscape 6000x4000 on 4x6 @ 300 DPI => 1800x1200 canvas, plenty of DPI
    let landscape = solve_layout(6000, 4000, &style, &profile).expect("landscape layout");
    assert_eq!(landscape.canvas_width, 1800);
    assert_eq!(landscape.canvas_height, 1200);
    assert_eq!(landscape.target_dpi, Some(300.0));
    assert!(landscape.effective_dpi.unwrap() > 240.0);
    assert!(landscape.warnings.is_empty());

    // Portrait 4000x6000 with auto_orient => 1200x1800 canvas
    let portrait = solve_layout(4000, 6000, &style, &profile).expect("portrait layout");
    assert_eq!(portrait.canvas_width, 1200);
    assert_eq!(portrait.canvas_height, 1800);
    assert!(portrait.warnings.is_empty());

    // Low-res 800x600 without upscale still triggers effective_dpi warning when inner area is larger
    let mut upscale_profile = profile.clone();
    if let TargetConfig::Print(ref mut t) = upscale_profile.target {
        t.allow_upscale = true;
    }
    let low = solve_layout(800, 600, &style, &upscale_profile).expect("low dpi layout");
    assert_eq!(low.warnings.len(), 1);
    assert!(matches!(
        low.warnings[0].code,
        WarningCode::EffectiveDpiBelowThreshold { .. }
    ));
}

#[test]
fn solves_social_video_and_original_layouts() {
    let style = builtin_style("minimal-white").expect("style");

    let social = builtin_profile("social-2048-srgb").expect("social");
    let s_big = solve_layout(6000, 4000, &style, &social).expect("social big");
    assert_eq!(s_big.canvas_width.max(s_big.canvas_height), 2048);
    assert!(s_big.photo_rect.width < 6000);

    let s_small = solve_layout(800, 600, &style, &social).expect("social small");
    assert_eq!(s_small.photo_rect.width, 800);
    assert_eq!(s_small.photo_rect.height, 600);
    assert!(s_small.canvas_width.max(s_small.canvas_height) <= 2048);

    let video = builtin_profile("video-4k-16x9").expect("video");
    let v_land = solve_layout(6000, 4000, &style, &video).expect("video land");
    let v_port = solve_layout(4000, 6000, &style, &video).expect("video port");
    assert_eq!((v_land.canvas_width, v_land.canvas_height), (3840, 2160));
    assert_eq!((v_port.canvas_width, v_port.canvas_height), (3840, 2160));

    let mut original = social.clone();
    original.target = TargetConfig::Original(colophon_core::OriginalTarget {
        aspect: colophon_core::Aspect::Ratio {
            width: 16.0,
            height: 9.0,
        },
    });
    let orig = solve_layout(2000, 1500, &style, &original).expect("original");
    assert_eq!(orig.photo_rect.width, 2000);
    assert_eq!(orig.photo_rect.height, 1500);
    assert!(orig.canvas_width > 2000 && orig.canvas_height > 1500);
}

#[test]
fn solid_background_rejects_alpha_and_invalid_colors() {
    let bad = SPEC_GALLERY_STYLE_TOML.replace("#FFFFFF", "#FFFFFF80");
    let doc = parse_toml_document(&bad).expect("parse style");
    let err = validate_document(&doc).expect_err("solid background must reject alpha");
    assert!(err.to_string().contains("background.color"));
}

#[test]
fn aggregates_multiple_validation_errors() {
    let bad = r#"
schema_version = 1
kind = "profile"

[target]
mode = "social"
max_long_edge_px = 0
min_quality = 150

[export]
quality = 0
"#;
    let doc = parse_toml_document(bad).expect("parse bad profile");
    let err = validate_document(&doc).expect_err("must fail validation");
    assert!(err.issues.len() >= 4, "expected >=4 issues, got: {err}");
}

#[test]
fn postcard_date_overlay_builtin_matches_toml_and_defaults() {
    let builtin = builtin_style("postcard-date-overlay").expect("builtin postcard style");
    let toml_path = Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../presets/postcard-date-overlay.toml");
    let doc = load_document_from_path(&toml_path).expect("load postcard-date-overlay.toml");
    validate_document(&doc).expect("validate postcard-date-overlay.toml");

    let ConfigDocument::Style(style_doc) = doc else {
        panic!("expected style document");
    };
    assert_eq!(builtin, style_doc.body());

    // Preserve 6.5% bleed-compensated white border.
    assert_eq!(builtin.frame.padding.top, Length::ratio(0.065));
    assert_eq!(builtin.frame.padding.right, Length::ratio(0.065));
    assert_eq!(builtin.frame.padding.bottom, Length::ratio(0.065));
    assert_eq!(builtin.frame.padding.left, Length::ratio(0.065));

    // Exactly one date overlay element matching gallery defaults.
    assert_eq!(builtin.elements.len(), 1);
    let ElementConfig::Text(el) = &builtin.elements[0] else {
        panic!("expected text element");
    };
    assert_eq!(el.id.as_deref(), Some("date_overlay"));
    assert_eq!(el.template, "{date:%b %d, %Y}");
    assert_eq!(el.font_family, "assets/fonts/NotoSerifSC-VF.ttf");
    assert_eq!(el.font_weight, 500);
    assert_eq!(el.align, TextAlign::Center);
    assert_eq!(el.font_size, Length::ratio(0.04));
    assert_eq!(el.letter_spacing, Length::ratio(0.003));
    assert_eq!(el.color, Color::new("#FAF8F5E6"));
    assert_eq!(el.shadow, None);
    assert_eq!(el.backdrop, None);
    assert_eq!(
        el.stroke,
        Some(TextStrokeConfig {
            width: Length::ratio(0.0009),
            blur_radius: Length::ratio(0.0024),
            color: Color::new("#000000A6"),
        })
    );
    assert!(!el.auto_contrast);
    assert_eq!(el.contrast_mode, TextContrastMode::Off);
    assert_eq!(el.zone, LayoutZone::Photo);
    assert_eq!(el.anchor, Anchor::BottomCenter);
    assert_eq!(
        el.offset,
        Offset2D {
            x: Length::ratio(0.0),
            y: Length::ratio(-0.050),
        }
    );
}
