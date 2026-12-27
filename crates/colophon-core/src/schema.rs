use std::fmt;
use std::fs;
use std::path::Path;

use serde::de::{self, Visitor};
use serde::{Deserialize, Deserializer, Serialize, Serializer};
use thiserror::Error;

pub const SCHEMA_VERSION: u32 = 2;

#[derive(Debug, Error)]
pub enum SchemaError {
    #[error("failed to read config file '{path}': {source}")]
    Io {
        path: String,
        #[source]
        source: std::io::Error,
    },
    #[error("unsupported config extension '{ext}' for '{path}' (expected .toml or .json)")]
    UnsupportedExtension { path: String, ext: String },
    #[error("TOML parse error: {0}")]
    TomlParse(#[from] toml::de::Error),
    #[error("TOML serialize error: {0}")]
    TomlSerialize(#[from] toml::ser::Error),
    #[error("JSON parse error: {0}")]
    JsonParse(#[from] serde_json::Error),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum ConfigDocument {
    Style(StyleDocument),
    Profile(ProfileDocument),
    Job(JobDocument),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MetaConfig {
    #[serde(default)]
    pub id: Option<String>,
    #[serde(default)]
    pub name: Option<String>,
    #[serde(default)]
    pub description: Option<String>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LengthUnit {
    Ratio,
    Px,
    Mm,
    Pt,
}

impl fmt::Display for LengthUnit {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        let name = match self {
            Self::Ratio => "ratio",
            Self::Px => "px",
            Self::Mm => "mm",
            Self::Pt => "pt",
        };
        f.write_str(name)
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Length {
    pub unit: LengthUnit,
    pub value: f64,
}

impl Length {
    pub const fn ratio(value: f64) -> Self {
        Self {
            unit: LengthUnit::Ratio,
            value,
        }
    }

    pub const fn px(value: f64) -> Self {
        Self {
            unit: LengthUnit::Px,
            value,
        }
    }

    pub const fn mm(value: f64) -> Self {
        Self {
            unit: LengthUnit::Mm,
            value,
        }
    }

    pub const fn pt(value: f64) -> Self {
        Self {
            unit: LengthUnit::Pt,
            value,
        }
    }

    pub fn is_physical(&self) -> bool {
        matches!(self.unit, LengthUnit::Mm | LengthUnit::Pt)
    }

    /// Convert this length into pixels using the canvas short edge and optional DPI.
    pub fn to_px(&self, canvas_short_edge_px: f64, dpi: Option<f64>) -> Option<f64> {
        match self.unit {
            LengthUnit::Ratio => Some(self.value * canvas_short_edge_px),
            LengthUnit::Px => Some(self.value),
            LengthUnit::Mm => dpi.map(|d| self.value * d / 25.4),
            LengthUnit::Pt => dpi.map(|d| self.value * d / 72.0),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct Rgba {
    pub r: u8,
    pub g: u8,
    pub b: u8,
    pub a: u8,
}

#[derive(Debug, Clone, PartialEq, Eq, Serialize, Deserialize)]
#[serde(transparent)]
pub struct Color(pub String);

impl Color {
    pub fn new(hex: impl Into<String>) -> Self {
        Self(hex.into())
    }

    pub fn as_str(&self) -> &str {
        self.0.as_str()
    }

    pub fn has_alpha(&self) -> bool {
        self.0.len() == 9
    }

    pub fn parse_rgba(&self) -> Result<Rgba, String> {
        let raw = self.0.as_str();
        if !raw.starts_with('#') {
            return Err(format!(
                "invalid color '{raw}': must start with '#' (#RRGGBB or #RRGGBBAA)"
            ));
        }
        let hex = &raw[1..];
        if (hex.len() != 6 && hex.len() != 8) || !hex.bytes().all(|b| b.is_ascii_hexdigit()) {
            return Err(format!(
                "invalid color '{raw}': expected #RRGGBB or #RRGGBBAA hex string"
            ));
        }
        let r = u8::from_str_radix(&hex[0..2], 16).map_err(|e| e.to_string())?;
        let g = u8::from_str_radix(&hex[2..4], 16).map_err(|e| e.to_string())?;
        let b = u8::from_str_radix(&hex[4..6], 16).map_err(|e| e.to_string())?;
        let a = if hex.len() == 8 {
            u8::from_str_radix(&hex[6..8], 16).map_err(|e| e.to_string())?
        } else {
            255
        };
        Ok(Rgba { r, g, b, a })
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Aspect {
    Photo,
    Ratio { width: f64, height: f64 },
}

impl Default for Aspect {
    fn default() -> Self {
        Self::Photo
    }
}

impl Aspect {
    pub fn parse(raw: &str) -> Result<Self, String> {
        let trimmed = raw.trim();
        if trimmed.eq_ignore_ascii_case("photo") {
            return Ok(Self::Photo);
        }
        let Some((w_str, h_str)) = trimmed.split_once(':') else {
            return Err(format!(
                "invalid aspect '{raw}': expected 'photo' or 'W:H' (e.g. '16:9')"
            ));
        };
        let width: f64 = w_str
            .trim()
            .parse()
            .map_err(|_| format!("invalid aspect width in '{raw}'"))?;
        let height: f64 = h_str
            .trim()
            .parse()
            .map_err(|_| format!("invalid aspect height in '{raw}'"))?;
        if !width.is_finite() || !height.is_finite() || width <= 0.0 || height <= 0.0 {
            return Err(format!(
                "invalid aspect '{raw}': width and height must be positive finite numbers"
            ));
        }
        Ok(Self::Ratio { width, height })
    }

    pub fn ratio(&self, source_width: u32, source_height: u32) -> f64 {
        match self {
            Self::Photo => source_width as f64 / source_height as f64,
            Self::Ratio { width, height } => *width / *height,
        }
    }
}

impl fmt::Display for Aspect {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        match self {
            Self::Photo => f.write_str("photo"),
            Self::Ratio { width, height } => write!(f, "{width}:{height}"),
        }
    }
}

impl Serialize for Aspect {
    fn serialize<S: Serializer>(&self, serializer: S) -> Result<S::Ok, S::Error> {
        serializer.serialize_str(&self.to_string())
    }
}

impl<'de> Deserialize<'de> for Aspect {
    fn deserialize<D: Deserializer<'de>>(deserializer: D) -> Result<Self, D::Error> {
        struct AspectVisitor;

        impl Visitor<'_> for AspectVisitor {
            type Value = Aspect;

            fn expecting(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
                formatter.write_str("'photo' or a ratio string like '16:9'")
            }

            fn visit_str<E: de::Error>(self, value: &str) -> Result<Self::Value, E> {
                Aspect::parse(value).map_err(de::Error::custom)
            }
        }

        deserializer.deserialize_str(AspectVisitor)
    }
}

// ---------- Profile ----------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ProfileDocument {
    pub schema_version: u32,
    #[serde(default)]
    pub meta: Option<MetaConfig>,
    pub target: TargetConfig,
    #[serde(default)]
    pub color: ColorConfig,
    #[serde(default)]
    pub metadata: MetadataConfig,
    #[serde(default)]
    pub export: ExportConfig,
}

impl ProfileDocument {
    pub fn body(&self) -> ProfileBody {
        ProfileBody {
            meta: self.meta.clone(),
            target: self.target.clone(),
            color: self.color.clone(),
            metadata: self.metadata.clone(),
            export: self.export.clone(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ProfileBody {
    #[serde(default)]
    pub meta: Option<MetaConfig>,
    pub target: TargetConfig,
    #[serde(default)]
    pub color: ColorConfig,
    #[serde(default)]
    pub metadata: MetadataConfig,
    #[serde(default)]
    pub export: ExportConfig,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "mode", rename_all = "snake_case")]
pub enum TargetConfig {
    Print(PrintTarget),
    Social(SocialTarget),
    Video(VideoTarget),
    Original(OriginalTarget),
}

impl TargetConfig {
    pub fn is_print(&self) -> bool {
        matches!(self, Self::Print(_))
    }

    pub fn default_icc_policy(&self) -> IccPolicy {
        match self {
            Self::Print(_) | Self::Original(_) => IccPolicy::Preserve,
            Self::Social(_) | Self::Video(_) => IccPolicy::Srgb,
        }
    }

    pub fn default_exif_policy(&self) -> ExifPolicy {
        match self {
            Self::Social(_) => ExifPolicy::StripSensitive,
            Self::Video(_) => ExifPolicy::StripAll,
            Self::Print(_) | Self::Original(_) => ExifPolicy::PreserveAll,
        }
    }

    pub fn default_write_dpi(&self) -> bool {
        matches!(self, Self::Print(_))
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PrintTarget {
    #[serde(default = "default_print_dpi")]
    pub dpi: f64,
    #[serde(default)]
    pub width_mm: Option<f64>,
    #[serde(default)]
    pub height_mm: Option<f64>,
    #[serde(default = "default_true")]
    pub auto_orient: bool,
    #[serde(default)]
    pub aspect: Option<Aspect>,
    #[serde(default)]
    pub long_edge_mm: Option<f64>,
    #[serde(default)]
    pub short_edge_mm: Option<f64>,
    #[serde(default = "default_min_effective_dpi")]
    pub min_effective_dpi: f64,
    #[serde(default)]
    pub allow_upscale: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SocialTarget {
    #[serde(default)]
    pub aspect: Aspect,
    pub max_long_edge_px: u32,
    #[serde(default)]
    pub max_file_size_kb: Option<u32>,
    #[serde(default = "default_min_quality")]
    pub min_quality: u8,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct VideoTarget {
    pub width_px: u32,
    pub height_px: u32,
    #[serde(default)]
    pub allow_upscale: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct OriginalTarget {
    #[serde(default)]
    pub aspect: Aspect,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum IccPolicy {
    Srgb,
    Preserve,
    Custom,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ColorConfig {
    #[serde(default)]
    pub icc_policy: Option<IccPolicy>,
    #[serde(default)]
    pub icc_profile_path: Option<String>,
}

impl ColorConfig {
    pub fn effective_icc_policy(&self, target: &TargetConfig) -> IccPolicy {
        self.icc_policy
            .unwrap_or_else(|| target.default_icc_policy())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExifPolicy {
    StripSensitive,
    StripAll,
    PreserveAll,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct MetadataConfig {
    #[serde(default = "default_true")]
    pub auto_orient: bool,
    #[serde(default)]
    pub exif_policy: Option<ExifPolicy>,
}

impl Default for MetadataConfig {
    fn default() -> Self {
        Self {
            auto_orient: true,
            exif_policy: None,
        }
    }
}

impl MetadataConfig {
    pub fn effective_exif_policy(&self, target: &TargetConfig) -> ExifPolicy {
        self.exif_policy
            .unwrap_or_else(|| target.default_exif_policy())
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum ExportFormat {
    Jpeg,
    Png,
    Webp,
    Tiff,
}

impl Default for ExportFormat {
    fn default() -> Self {
        Self::Jpeg
    }
}

impl ExportFormat {
    pub fn extension(&self) -> &'static str {
        match self {
            Self::Jpeg => "jpeg",
            Self::Png => "png",
            Self::Webp => "webp",
            Self::Tiff => "tiff",
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct ExportConfig {
    #[serde(default)]
    pub format: ExportFormat,
    #[serde(default = "default_export_quality")]
    pub quality: u8,
    #[serde(default)]
    pub write_dpi: Option<bool>,
}

impl Default for ExportConfig {
    fn default() -> Self {
        Self {
            format: ExportFormat::Jpeg,
            quality: default_export_quality(),
            write_dpi: None,
        }
    }
}

impl ExportConfig {
    pub fn effective_write_dpi(&self, target: &TargetConfig) -> bool {
        self.write_dpi
            .unwrap_or_else(|| target.default_write_dpi())
    }
}

// ---------- Style ----------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct StyleDocument {
    pub schema_version: u32,
    #[serde(default)]
    pub meta: Option<MetaConfig>,
    #[serde(default)]
    pub frame: FrameConfig,
    pub background: BackgroundConfig,
    #[serde(default)]
    pub photo: PhotoConfig,
    #[serde(default)]
    pub elements: Vec<ElementConfig>,
}

impl StyleDocument {
    pub fn body(&self) -> StyleBody {
        StyleBody {
            meta: self.meta.clone(),
            frame: self.frame.clone(),
            background: self.background.clone(),
            photo: self.photo.clone(),
            elements: self.elements.clone(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct StyleBody {
    #[serde(default)]
    pub meta: Option<MetaConfig>,
    #[serde(default)]
    pub frame: FrameConfig,
    pub background: BackgroundConfig,
    #[serde(default)]
    pub photo: PhotoConfig,
    #[serde(default)]
    pub elements: Vec<ElementConfig>,
}

#[derive(Debug, Clone, Default, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct FrameConfig {
    #[serde(default)]
    pub padding: PaddingConfig,
    #[serde(default)]
    pub photo_fit: PhotoFit,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PaddingConfig {
    #[serde(default = "default_padding")]
    pub top: Length,
    #[serde(default = "default_padding")]
    pub right: Length,
    #[serde(default = "default_padding")]
    pub bottom: Length,
    #[serde(default = "default_padding")]
    pub left: Length,
}

impl Default for PaddingConfig {
    fn default() -> Self {
        Self {
            top: default_padding(),
            right: default_padding(),
            bottom: default_padding(),
            left: default_padding(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum PhotoFit {
    Contain,
    Cover,
}

impl Default for PhotoFit {
    fn default() -> Self {
        Self::Contain
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum BackgroundConfig {
    Solid(SolidBackground),
    BlurredPhoto(BlurredPhotoBackground),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct SolidBackground {
    pub color: Color,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct BlurredPhotoBackground {
    pub blur_radius: Length,
    #[serde(default = "default_blur_extra_scale")]
    pub extra_scale: f64,
    #[serde(default)]
    pub fit_mode: BlurFitMode,
    #[serde(default = "default_opacity")]
    pub opacity: f64,
    #[serde(default = "default_blur_fallback_color")]
    pub fallback_color: Color,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum BlurFitMode {
    Cover,
    Contain,
}

impl Default for BlurFitMode {
    fn default() -> Self {
        Self::Cover
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PhotoConfig {
    #[serde(default = "default_zero_px")]
    pub corner_radius: Length,
    #[serde(default)]
    pub shadow: PhotoShadowConfig,
}

impl Default for PhotoConfig {
    fn default() -> Self {
        Self {
            corner_radius: default_zero_px(),
            shadow: PhotoShadowConfig::default(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct PhotoShadowConfig {
    #[serde(default)]
    pub enabled: bool,
    #[serde(default = "default_zero_px")]
    pub offset_x: Length,
    #[serde(default = "default_zero_px")]
    pub offset_y: Length,
    #[serde(default = "default_zero_px")]
    pub blur_radius: Length,
    #[serde(default = "default_shadow_color")]
    pub color: Color,
}

impl Default for PhotoShadowConfig {
    fn default() -> Self {
        Self {
            enabled: false,
            offset_x: default_zero_px(),
            offset_y: default_zero_px(),
            blur_radius: default_zero_px(),
            color: default_shadow_color(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LayoutZone {
    BottomBar,
    TopBar,
    LeftBar,
    RightBar,
    Canvas,
    Photo,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Anchor {
    TopLeft,
    TopCenter,
    TopRight,
    CenterLeft,
    Center,
    CenterRight,
    BottomLeft,
    BottomCenter,
    BottomRight,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct Offset2D {
    #[serde(default = "default_zero_px")]
    pub x: Length,
    #[serde(default = "default_zero_px")]
    pub y: Length,
}

impl Default for Offset2D {
    fn default() -> Self {
        Self {
            x: default_zero_px(),
            y: default_zero_px(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(tag = "kind", rename_all = "snake_case")]
pub enum ElementConfig {
    Text(TextElement),
    Logo(LogoElement),
    Divider(DividerElement),
}

impl ElementConfig {
    pub fn id(&self) -> Option<&str> {
        match self {
            Self::Text(el) => el.id.as_deref(),
            Self::Logo(el) => el.id.as_deref(),
            Self::Divider(el) => el.id.as_deref(),
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum MissingFieldPolicy {
    Omit,
    Placeholder,
}

impl Default for MissingFieldPolicy {
    fn default() -> Self {
        Self::Omit
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TextAlign {
    Left,
    Center,
    Right,
}

impl Default for TextAlign {
    fn default() -> Self {
        Self::Left
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TextShadowConfig {
    #[serde(default = "default_zero_px")]
    pub offset_x: Length,
    #[serde(default = "default_zero_px")]
    pub offset_y: Length,
    #[serde(default = "default_zero_px")]
    pub blur_radius: Length,
    pub color: Color,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TextContrastMode {
    Off,
    Block,
    PerChar,
}

impl Default for TextContrastMode {
    fn default() -> Self {
        Self::Off
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TextBackdropConfig {
    #[serde(default = "default_backdrop_padding_x")]
    pub padding_x: Length,
    #[serde(default = "default_backdrop_padding_y")]
    pub padding_y: Length,
    #[serde(default = "default_backdrop_blur_radius")]
    pub blur_radius: Length,
    #[serde(default = "default_backdrop_color")]
    pub color: Color,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TextStrokeConfig {
    #[serde(default = "default_stroke_width")]
    pub width: Length,
    #[serde(default = "default_zero_px")]
    pub blur_radius: Length,
    #[serde(default = "default_stroke_color")]
    pub color: Color,
}

fn default_backdrop_padding_x() -> Length {
    Length::ratio(0.024)
}

fn default_backdrop_padding_y() -> Length {
    Length::ratio(0.012)
}

fn default_backdrop_blur_radius() -> Length {
    Length::ratio(0.022)
}

fn default_backdrop_color() -> Color {
    Color::new("#00000073")
}

fn default_stroke_width() -> Length {
    Length::ratio(0.0012)
}

fn default_stroke_color() -> Color {
    Color::new("#000000B8")
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct TextElement {
    #[serde(default)]
    pub id: Option<String>,
    pub zone: LayoutZone,
    pub anchor: Anchor,
    #[serde(default)]
    pub offset: Offset2D,
    pub template: String,
    #[serde(default)]
    pub missing_field_policy: MissingFieldPolicy,
    #[serde(default)]
    pub placeholder: String,
    pub font_family: String,
    #[serde(default = "default_font_weight")]
    pub font_weight: u16,
    pub font_size: Length,
    pub color: Color,
    #[serde(default)]
    pub align: TextAlign,
    #[serde(default = "default_line_height")]
    pub line_height: f64,
    #[serde(default = "default_zero_px")]
    pub letter_spacing: Length,
    #[serde(default)]
    pub shadow: Option<TextShadowConfig>,
    #[serde(default)]
    pub auto_contrast: bool,
    #[serde(default)]
    pub contrast_mode: TextContrastMode,
    #[serde(default)]
    pub backdrop: Option<TextBackdropConfig>,
    #[serde(default)]
    pub stroke: Option<TextStrokeConfig>,
}

impl TextElement {
    /// Resolve the effective contrast mode, preserving legacy `auto_contrast = true`.
    pub fn effective_contrast_mode(&self) -> TextContrastMode {
        if self.contrast_mode != TextContrastMode::Off {
            self.contrast_mode
        } else if self.auto_contrast {
            TextContrastMode::Block
        } else {
            TextContrastMode::Off
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum LogoFallback {
    Omit,
    Error,
}

impl Default for LogoFallback {
    fn default() -> Self {
        Self::Omit
    }
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct LogoElement {
    #[serde(default)]
    pub id: Option<String>,
    pub zone: LayoutZone,
    pub anchor: Anchor,
    #[serde(default)]
    pub offset: Offset2D,
    pub source: String,
    pub height: Length,
    #[serde(default)]
    pub tint: Option<Color>,
    #[serde(default)]
    pub fallback: LogoFallback,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum DividerOrientation {
    Vertical,
    Horizontal,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct DividerElement {
    #[serde(default)]
    pub id: Option<String>,
    pub zone: LayoutZone,
    pub anchor: Anchor,
    #[serde(default)]
    pub offset: Offset2D,
    pub orientation: DividerOrientation,
    pub length: Length,
    pub thickness: Length,
    pub color: Color,
}

// ---------- Job ----------

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct IoConfig {
    pub input: String,
    pub output: String,
    #[serde(default = "default_filename_template")]
    pub filename_template: String,
    #[serde(default)]
    pub overwrite: bool,
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum StyleRef {
    NameOrPath(String),
    Inline(Box<StyleBody>),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(untagged)]
pub enum ProfileRef {
    NameOrPath(String),
    Inline(Box<ProfileBody>),
}

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(deny_unknown_fields)]
pub struct JobDocument {
    pub schema_version: u32,
    #[serde(default)]
    pub meta: Option<MetaConfig>,
    pub io: IoConfig,
    pub style: StyleRef,
    pub profiles: Vec<ProfileRef>,
}

// ---------- Codec helpers ----------

pub fn parse_toml_document(input: &str) -> Result<ConfigDocument, SchemaError> {
    Ok(toml::from_str(input)?)
}

pub fn parse_json_document(input: &str) -> Result<ConfigDocument, SchemaError> {
    Ok(serde_json::from_str(input)?)
}

pub fn to_toml_string(doc: &ConfigDocument) -> Result<String, SchemaError> {
    Ok(toml::to_string_pretty(doc)?)
}

pub fn to_json_string(doc: &ConfigDocument) -> Result<String, SchemaError> {
    Ok(serde_json::to_string_pretty(doc)?)
}

pub fn load_document_from_path(path: &Path) -> Result<ConfigDocument, SchemaError> {
    let raw = fs::read_to_string(path).map_err(|source| SchemaError::Io {
        path: path.display().to_string(),
        source,
    })?;
    let ext = path
        .extension()
        .and_then(|s| s.to_str())
        .map(|s| s.to_ascii_lowercase())
        .unwrap_or_default();
    match ext.as_str() {
        "toml" => parse_toml_document(&raw),
        "json" => parse_json_document(&raw),
        _ => Err(SchemaError::UnsupportedExtension {
            path: path.display().to_string(),
            ext,
        }),
    }
}

// ---------- Defaults ----------

fn default_true() -> bool {
    true
}

fn default_print_dpi() -> f64 {
    300.0
}

fn default_min_effective_dpi() -> f64 {
    240.0
}

fn default_min_quality() -> u8 {
    70
}

fn default_export_quality() -> u8 {
    95
}

fn default_padding() -> Length {
    Length::ratio(0.05)
}

fn default_zero_px() -> Length {
    Length::px(0.0)
}

fn default_blur_extra_scale() -> f64 {
    1.5
}

fn default_opacity() -> f64 {
    1.0
}

fn default_blur_fallback_color() -> Color {
    Color::new("#12161E")
}

fn default_shadow_color() -> Color {
    Color::new("#00000040")
}

fn default_font_weight() -> u16 {
    400
}

fn default_line_height() -> f64 {
    1.3
}

fn default_filename_template() -> String {
    "{stem}_{profile}".to_string()
}
