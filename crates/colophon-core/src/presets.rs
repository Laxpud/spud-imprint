use std::path::Path;

use thiserror::Error;

use crate::schema::{
    load_document_from_path, Anchor, Aspect, BackgroundConfig, BlurFitMode, BlurredPhotoBackground,
    Color, ColorConfig, ConfigDocument, DividerElement, DividerOrientation, ElementConfig,
    ExifPolicy, ExportConfig, ExportFormat, FrameConfig, IccPolicy, LayoutZone, Length,
    LogoElement, LogoFallback, MetaConfig, MetadataConfig, MissingFieldPolicy, Offset2D,
    PaddingConfig, PhotoConfig, PhotoFit, PhotoShadowConfig, PrintTarget, ProfileBody, ProfileRef,
    SchemaError, SocialTarget, SolidBackground, StyleBody, StyleRef, TargetConfig, TextAlign,
    TextElement, TextBackdropConfig, TextContrastMode, TextShadowConfig, VideoTarget,
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct PresetInfo {
    pub id: &'static str,
    pub name: &'static str,
    pub description: &'static str,
}

#[derive(Debug, Error)]
pub enum PresetError {
    #[error("unknown built-in {kind} preset and file not found: '{reference}'")]
    NotFound {
        kind: &'static str,
        reference: String,
    },
    #[error("expected a '{expected}' document in '{reference}', found '{actual}'")]
    WrongKind {
        reference: String,
        expected: &'static str,
        actual: &'static str,
    },
    #[error("{0}")]
    Schema(#[from] SchemaError),
}

const BUILTIN_PROFILE_INFO: &[PresetInfo] = &[
    PresetInfo {
        id: "print-4x6-300dpi",
        name: "6寸相纸 300 DPI",
        description: "4x6 inch (152.4x101.6 mm) print profile at 300 DPI with ICC preserved",
    },
    PresetInfo {
        id: "print-canon-kp108in-300dpi",
        name: "佳能 KP-108IN 明信片 300 DPI",
        description: "Canon SELPHY KP-108IN postcard (100x148 mm) print profile at 300 DPI in sRGB",
    },
    PresetInfo {
        id: "print-a4-300dpi",
        name: "A4 300 DPI",
        description: "A4 (297x210 mm) print profile at 300 DPI with ICC preserved",
    },
    PresetInfo {
        id: "social-2048-srgb",
        name: "流媒体 2048px sRGB",
        description: "Web/social sharing profile capped at 2048px long edge with sensitive EXIF stripped",
    },
    PresetInfo {
        id: "video-4k-16x9",
        name: "4K 视频帧 16:9",
        description: "Exact 3840x2160 sRGB frame profile for video editing timelines",
    },
];

const BUILTIN_STYLE_INFO: &[PresetInfo] = &[
    PresetInfo {
        id: "gallery-bottom-bar",
        name: "画廊白底栏",
        description: "Asymmetric white gallery mat with camera info, brand logo, divider, and exposure block",
    },
    PresetInfo {
        id: "minimal-white",
        name: "极简白框",
        description: "Clean uniform white frame with centered date imprint",
    },
    PresetInfo {
        id: "postcard-date-overlay",
        name: "明信片白边日期印",
        description: "Bleed-compensated 6.5% white border (5 mm visible after KP-108IN borderless crop) with Noto Serif date overlay",
    },
    PresetInfo {
        id: "blurred-poster",
        name: "模糊海报框",
        description: "Blurred photo backdrop with soft rounded corners, drop shadow, and white caption",
    },
];

pub fn list_builtin_profiles() -> &'static [PresetInfo] {
    BUILTIN_PROFILE_INFO
}

pub fn list_builtin_styles() -> &'static [PresetInfo] {
    BUILTIN_STYLE_INFO
}

pub fn builtin_profile(id: &str) -> Option<ProfileBody> {
    match id {
        "print-4x6-300dpi" => Some(ProfileBody {
            meta: Some(MetaConfig {
                id: Some("print-4x6-300dpi".into()),
                name: Some("6寸相纸 300 DPI".into()),
                description: None,
            }),
            target: TargetConfig::Print(PrintTarget {
                dpi: 300.0,
                width_mm: Some(152.4),
                height_mm: Some(101.6),
                auto_orient: true,
                aspect: None,
                long_edge_mm: None,
                short_edge_mm: None,
                min_effective_dpi: 240.0,
                allow_upscale: false,
            }),
            color: ColorConfig {
                icc_policy: Some(IccPolicy::Preserve),
                icc_profile_path: None,
            },
            metadata: MetadataConfig {
                auto_orient: true,
                exif_policy: Some(ExifPolicy::PreserveAll),
            },
            export: ExportConfig {
                format: ExportFormat::Jpeg,
                quality: 98,
                write_dpi: Some(true),
            },
        }),
        "print-canon-kp108in-300dpi" => Some(ProfileBody {
            meta: Some(MetaConfig {
                id: Some("print-canon-kp108in-300dpi".into()),
                name: Some("佳能 KP-108IN 明信片 300 DPI".into()),
                description: Some(
                    "Canon SELPHY KP-108IN postcard (100x148 mm) print profile at 300 DPI in sRGB"
                        .into(),
                ),
            }),
            target: TargetConfig::Print(PrintTarget {
                dpi: 300.0,
                width_mm: Some(100.0),
                height_mm: Some(148.0),
                auto_orient: true,
                aspect: None,
                long_edge_mm: None,
                short_edge_mm: None,
                min_effective_dpi: 240.0,
                allow_upscale: false,
            }),
            color: ColorConfig {
                icc_policy: Some(IccPolicy::Srgb),
                icc_profile_path: None,
            },
            metadata: MetadataConfig {
                auto_orient: true,
                exif_policy: Some(ExifPolicy::PreserveAll),
            },
            export: ExportConfig {
                format: ExportFormat::Jpeg,
                quality: 98,
                write_dpi: Some(true),
            },
        }),
        "print-a4-300dpi" => Some(ProfileBody {
            meta: Some(MetaConfig {
                id: Some("print-a4-300dpi".into()),
                name: Some("A4 300 DPI".into()),
                description: None,
            }),
            target: TargetConfig::Print(PrintTarget {
                dpi: 300.0,
                width_mm: Some(297.0),
                height_mm: Some(210.0),
                auto_orient: true,
                aspect: None,
                long_edge_mm: None,
                short_edge_mm: None,
                min_effective_dpi: 240.0,
                allow_upscale: false,
            }),
            color: ColorConfig {
                icc_policy: Some(IccPolicy::Preserve),
                icc_profile_path: None,
            },
            metadata: MetadataConfig {
                auto_orient: true,
                exif_policy: Some(ExifPolicy::PreserveAll),
            },
            export: ExportConfig {
                format: ExportFormat::Jpeg,
                quality: 98,
                write_dpi: Some(true),
            },
        }),
        "social-2048-srgb" => Some(ProfileBody {
            meta: Some(MetaConfig {
                id: Some("social-2048-srgb".into()),
                name: Some("流媒体 2048px sRGB".into()),
                description: None,
            }),
            target: TargetConfig::Social(SocialTarget {
                aspect: Aspect::Photo,
                max_long_edge_px: 2048,
                max_file_size_kb: Some(5120),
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
                quality: 92,
                write_dpi: Some(false),
            },
        }),
        "video-4k-16x9" => Some(ProfileBody {
            meta: Some(MetaConfig {
                id: Some("video-4k-16x9".into()),
                name: Some("4K 视频帧 16:9".into()),
                description: None,
            }),
            target: TargetConfig::Video(VideoTarget {
                width_px: 3840,
                height_px: 2160,
                allow_upscale: false,
            }),
            color: ColorConfig {
                icc_policy: Some(IccPolicy::Srgb),
                icc_profile_path: None,
            },
            metadata: MetadataConfig {
                auto_orient: true,
                exif_policy: Some(ExifPolicy::StripAll),
            },
            export: ExportConfig {
                format: ExportFormat::Png,
                quality: 100,
                write_dpi: Some(false),
            },
        }),
        _ => None,
    }
}

pub fn builtin_style(id: &str) -> Option<StyleBody> {
    match id {
        "gallery-bottom-bar" => Some(StyleBody {
            meta: Some(MetaConfig {
                id: Some("gallery-bottom-bar".into()),
                name: Some("画廊白底栏".into()),
                description: None,
            }),
            frame: FrameConfig {
                padding: PaddingConfig {
                    top: Length::ratio(0.04),
                    right: Length::ratio(0.04),
                    bottom: Length::ratio(0.14),
                    left: Length::ratio(0.04),
                },
                photo_fit: PhotoFit::Contain,
            },
            background: BackgroundConfig::Solid(SolidBackground {
                color: Color::new("#FFFFFF"),
            }),
            photo: PhotoConfig::default(),
            elements: vec![
                ElementConfig::Text(TextElement {
                    id: Some("camera_info".into()),
                    zone: LayoutZone::BottomBar,
                    anchor: Anchor::CenterLeft,
                    offset: Offset2D {
                        x: Length::ratio(0.04),
                        y: Length::px(0.0),
                    },
                    template: "{make} {model}\n{lens}".into(),
                    missing_field_policy: MissingFieldPolicy::Omit,
                    placeholder: String::new(),
                    font_family: "sans-serif".into(),
                    font_weight: 600,
                    font_size: Length::ratio(0.022),
                    color: Color::new("#1F2329"),
                    align: TextAlign::Left,
                    line_height: 1.35,
                    letter_spacing: Length::px(0.0),
                    shadow: None,
                    auto_contrast: false,
                    contrast_mode: TextContrastMode::Off,
                    backdrop: None,
                    stroke: None,
                }),
                ElementConfig::Logo(LogoElement {
                    id: Some("brand_logo".into()),
                    zone: LayoutZone::BottomBar,
                    anchor: Anchor::CenterRight,
                    offset: Offset2D {
                        x: Length::ratio(-0.26),
                        y: Length::px(0.0),
                    },
                    source: "auto_exif_make".into(),
                    height: Length::ratio(0.032),
                    tint: None,
                    fallback: LogoFallback::Omit,
                }),
                ElementConfig::Divider(DividerElement {
                    id: Some("bar_divider".into()),
                    zone: LayoutZone::BottomBar,
                    anchor: Anchor::CenterRight,
                    offset: Offset2D {
                        x: Length::ratio(-0.24),
                        y: Length::px(0.0),
                    },
                    orientation: DividerOrientation::Vertical,
                    length: Length::ratio(0.055),
                    thickness: Length::ratio(0.0015),
                    color: Color::new("#D0D7DE"),
                }),
                ElementConfig::Text(TextElement {
                    id: Some("exposure_info".into()),
                    zone: LayoutZone::BottomBar,
                    anchor: Anchor::CenterRight,
                    offset: Offset2D {
                        x: Length::ratio(-0.04),
                        y: Length::px(0.0),
                    },
                    template: "{focal_length_35mm}  {aperture}  {shutter_speed}  ISO {iso}\n{date}"
                        .into(),
                    missing_field_policy: MissingFieldPolicy::Omit,
                    placeholder: String::new(),
                    font_family: "sans-serif".into(),
                    font_weight: 400,
                    font_size: Length::ratio(0.018),
                    color: Color::new("#57606A"),
                    align: TextAlign::Right,
                    line_height: 1.4,
                    letter_spacing: Length::px(0.0),
                    shadow: None,
                    auto_contrast: false,
                    contrast_mode: TextContrastMode::Off,
                    backdrop: None,
                    stroke: None,
                }),
            ],
        }),
        "minimal-white" => Some(StyleBody {
            meta: Some(MetaConfig {
                id: Some("minimal-white".into()),
                name: Some("极简白框".into()),
                description: None,
            }),
            frame: FrameConfig {
                padding: PaddingConfig {
                    top: Length::ratio(0.04),
                    right: Length::ratio(0.04),
                    bottom: Length::ratio(0.08),
                    left: Length::ratio(0.04),
                },
                photo_fit: PhotoFit::Contain,
            },
            background: BackgroundConfig::Solid(SolidBackground {
                color: Color::new("#FFFFFF"),
            }),
            photo: PhotoConfig::default(),
            elements: vec![ElementConfig::Text(TextElement {
                id: Some("date_caption".into()),
                zone: LayoutZone::BottomBar,
                anchor: Anchor::Center,
                offset: Offset2D::default(),
                template: "{date}".into(),
                missing_field_policy: MissingFieldPolicy::Omit,
                placeholder: String::new(),
                font_family: "serif".into(),
                font_weight: 400,
                font_size: Length::ratio(0.022),
                color: Color::new("#202020"),
                align: TextAlign::Center,
                line_height: 1.3,
                letter_spacing: Length::px(0.0),
                shadow: None,
                auto_contrast: false,
                contrast_mode: TextContrastMode::Off,
                backdrop: None,
                stroke: None,
            })],
        }),
        "postcard-date-overlay" => Some(StyleBody {
            meta: Some(MetaConfig {
                id: Some("postcard-date-overlay".into()),
                name: Some("明信片白边日期印".into()),
                description: Some(
                    "Bleed-compensated 6.5% white border (5 mm visible after KP-108IN borderless crop) with Noto Serif date overlay"
                        .into(),
                ),
            }),
            frame: FrameConfig {
                padding: PaddingConfig {
                    top: Length::ratio(0.065),
                    right: Length::ratio(0.065),
                    bottom: Length::ratio(0.065),
                    left: Length::ratio(0.065),
                },
                photo_fit: PhotoFit::Contain,
            },
            background: BackgroundConfig::Solid(SolidBackground {
                color: Color::new("#FFFFFF"),
            }),
            photo: PhotoConfig::default(),
            elements: vec![ElementConfig::Text(TextElement {
                id: Some("date_overlay".into()),
                zone: LayoutZone::Canvas,
                anchor: Anchor::BottomCenter,
                offset: Offset2D {
                    x: Length::ratio(0.0),
                    y: Length::ratio(-0.095),
                },
                template: "{date:%Y.%m.%d}".into(),
                missing_field_policy: MissingFieldPolicy::Omit,
                placeholder: String::new(),
                font_family: "assets/fonts/NotoSerifSC-VF.ttf".into(),
                font_weight: 400,
                font_size: Length::ratio(0.022),
                color: Color::new("#FAF8F5E6"),
                align: TextAlign::Center,
                line_height: 1.3,
                letter_spacing: Length::ratio(0.0025),
                shadow: Some(TextShadowConfig {
                    offset_x: Length::ratio(0.0),
                    offset_y: Length::ratio(0.0012),
                    blur_radius: Length::ratio(0.0035),
                    color: Color::new("#00000066"),
                }),
                auto_contrast: false,
                contrast_mode: TextContrastMode::Off,
                backdrop: Some(TextBackdropConfig {
                    padding_x: Length::ratio(0.024),
                    padding_y: Length::ratio(0.012),
                    blur_radius: Length::ratio(0.022),
                    color: Color::new("#00000073"),
                }),
                stroke: None,
            })],
        }),
        "blurred-poster" => Some(StyleBody {
            meta: Some(MetaConfig {
                id: Some("blurred-poster".into()),
                name: Some("模糊海报框".into()),
                description: None,
            }),
            frame: FrameConfig {
                padding: PaddingConfig {
                    top: Length::ratio(0.05),
                    right: Length::ratio(0.05),
                    bottom: Length::ratio(0.10),
                    left: Length::ratio(0.05),
                },
                photo_fit: PhotoFit::Contain,
            },
            background: BackgroundConfig::BlurredPhoto(BlurredPhotoBackground {
                blur_radius: Length::ratio(0.04),
                extra_scale: 1.6,
                fit_mode: BlurFitMode::Cover,
                opacity: 1.0,
                fallback_color: Color::new("#12161E"),
            }),
            photo: PhotoConfig {
                corner_radius: Length::ratio(0.014),
                shadow: PhotoShadowConfig {
                    enabled: true,
                    offset_x: Length::ratio(0.005),
                    offset_y: Length::ratio(0.008),
                    blur_radius: Length::ratio(0.016),
                    color: Color::new("#00000066"),
                },
            },
            elements: vec![ElementConfig::Text(TextElement {
                id: Some("poster_caption".into()),
                zone: LayoutZone::BottomBar,
                anchor: Anchor::Center,
                offset: Offset2D::default(),
                template: "{model}  ·  {date}".into(),
                missing_field_policy: MissingFieldPolicy::Omit,
                placeholder: String::new(),
                font_family: "serif".into(),
                font_weight: 500,
                font_size: Length::ratio(0.024),
                color: Color::new("#FFFFFF"),
                align: TextAlign::Center,
                line_height: 1.3,
                letter_spacing: Length::px(0.0),
                shadow: None,
                auto_contrast: false,
                contrast_mode: TextContrastMode::Off,
                backdrop: None,
                stroke: None,
            })],
        }),
        _ => None,
    }
}

pub fn resolve_style(style_ref: &StyleRef) -> Result<StyleBody, PresetError> {
    match style_ref {
        StyleRef::Inline(body) => Ok((**body).clone()),
        StyleRef::NameOrPath(name_or_path) => {
            if let Some(style) = builtin_style(name_or_path) {
                return Ok(style);
            }
            let path = Path::new(name_or_path);
            if !path.is_file() {
                return Err(PresetError::NotFound {
                    kind: "style",
                    reference: name_or_path.clone(),
                });
            }
            match load_document_from_path(path)? {
                ConfigDocument::Style(doc) => Ok(doc.body()),
                ConfigDocument::Profile(_) => Err(PresetError::WrongKind {
                    reference: name_or_path.clone(),
                    expected: "style",
                    actual: "profile",
                }),
                ConfigDocument::Job(_) => Err(PresetError::WrongKind {
                    reference: name_or_path.clone(),
                    expected: "style",
                    actual: "job",
                }),
            }
        }
    }
}

pub fn resolve_profile(profile_ref: &ProfileRef) -> Result<ProfileBody, PresetError> {
    match profile_ref {
        ProfileRef::Inline(body) => Ok((**body).clone()),
        ProfileRef::NameOrPath(name_or_path) => {
            if let Some(profile) = builtin_profile(name_or_path) {
                return Ok(profile);
            }
            let path = Path::new(name_or_path);
            if !path.is_file() {
                return Err(PresetError::NotFound {
                    kind: "profile",
                    reference: name_or_path.clone(),
                });
            }
            match load_document_from_path(path)? {
                ConfigDocument::Profile(doc) => Ok(doc.body()),
                ConfigDocument::Style(_) => Err(PresetError::WrongKind {
                    reference: name_or_path.clone(),
                    expected: "profile",
                    actual: "style",
                }),
                ConfigDocument::Job(_) => Err(PresetError::WrongKind {
                    reference: name_or_path.clone(),
                    expected: "profile",
                    actual: "job",
                }),
            }
        }
    }
}
