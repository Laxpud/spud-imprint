pub mod color;
pub mod elements;
pub mod export;
pub mod geometry;
pub mod imaging;
pub mod metadata;
pub mod pipeline;
pub mod presets;
pub mod schema;
pub mod validation;

pub use color::{process_icc_rgba8, ColorError};
pub use elements::{
    interpolate_template, list_system_font_families, render_elements_rgba,
    render_elements_rgba_with_bounds, ElementsError, InterpolatedTemplate, RenderedElementBox,
};
pub use export::{encode_image, EncodedImage, ExportError};
pub use geometry::{
    solve_layout, GeometryError, LayoutWarning, Rect, ResolvedLayout, WarningCode,
};
pub use imaging::{
    fast_gaussian_blur_rgba, load_photo, render_frame_rgba, resize_rgba_lanczos3, ImagingError,
    LoadedPhoto,
};
pub use metadata::{apply_exif_policy, read_photo_metadata, MetadataError, PhotoMetadata};
pub use pipeline::{
    collect_input_images, render_preview, render_preview_from_loaded, render_single,
    render_single_with_options, run_batch, run_batch_cancellable, run_batch_with_options,
    BatchItemResult, BatchProgressEvent, PipelineError, PreviewOutput, RenderOptions, RenderReport,
    SUPPORTED_EXTENSIONS,
};
pub use presets::{
    builtin_profile, builtin_style, list_builtin_profiles, list_builtin_styles, resolve_profile,
    resolve_style, PresetError, PresetInfo,
};
pub use schema::{
    load_document_from_path, parse_json_document, parse_toml_document, to_json_string,
    to_toml_string, Anchor, Aspect, BackgroundConfig, BlurFitMode, BlurredPhotoBackground, Color,
    ColorConfig, ConfigDocument, DividerElement, DividerOrientation, ElementConfig, ExifPolicy,
    ExportConfig, ExportFormat, FrameConfig, IccPolicy, IoConfig, JobDocument, LayoutZone, Length,
    LengthUnit, LogoElement, LogoFallback, MetaConfig, MetadataConfig, MissingFieldPolicy,
    Offset2D, OriginalTarget, PaddingConfig, PhotoConfig, PhotoFit, PhotoShadowConfig,
    PrintTarget, ProfileBody, ProfileDocument, ProfileRef, Rgba, SchemaError, SocialTarget,
    SolidBackground, StyleBody, StyleDocument, StyleRef, TargetConfig, TextAlign,
    TextBackdropConfig, TextContrastMode, TextElement, TextShadowConfig, TextStrokeConfig,
    VideoTarget, SCHEMA_VERSION,
};
pub use validation::{
    validate_document, validate_pair, validate_profile, validate_style, ValidationError,
    ValidationIssue,
};
