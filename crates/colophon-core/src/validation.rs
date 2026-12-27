use std::collections::HashSet;
use std::fmt;

use crate::schema::{
    BackgroundConfig, Color, ConfigDocument, ElementConfig, IccPolicy, JobDocument, Length,
    MissingFieldPolicy, ProfileBody, ProfileRef, StyleBody, StyleRef, TargetConfig, SCHEMA_VERSION,
};

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValidationIssue {
    pub field: String,
    pub message: String,
}

impl ValidationIssue {
    pub fn new(field: impl Into<String>, message: impl Into<String>) -> Self {
        Self {
            field: field.into(),
            message: message.into(),
        }
    }
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct ValidationError {
    pub issues: Vec<ValidationIssue>,
}

impl fmt::Display for ValidationError {
    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        writeln!(f, "Invalid configuration:")?;
        for issue in &self.issues {
            writeln!(f, "- {}: {}", issue.field, issue.message)?;
        }
        Ok(())
    }
}

impl std::error::Error for ValidationError {}

pub fn validate_document(doc: &ConfigDocument) -> Result<(), ValidationError> {
    let mut issues = Vec::new();
    match doc {
        ConfigDocument::Style(style) => {
            check_schema_version(&mut issues, style.schema_version);
            collect_style_issues(&mut issues, &style.body(), "");
        }
        ConfigDocument::Profile(profile) => {
            check_schema_version(&mut issues, profile.schema_version);
            collect_profile_issues(&mut issues, &profile.body(), "");
        }
        ConfigDocument::Job(job) => {
            check_schema_version(&mut issues, job.schema_version);
            collect_job_issues(&mut issues, job);
        }
    }
    finish(issues)
}

pub fn validate_profile(profile: &ProfileBody) -> Result<(), ValidationError> {
    let mut issues = Vec::new();
    collect_profile_issues(&mut issues, profile, "");
    finish(issues)
}

pub fn validate_style(style: &StyleBody) -> Result<(), ValidationError> {
    let mut issues = Vec::new();
    collect_style_issues(&mut issues, style, "");
    finish(issues)
}

/// Validate both a style and profile individually and check cross-object unit rules.
pub fn validate_pair(style: &StyleBody, profile: &ProfileBody) -> Result<(), ValidationError> {
    let mut issues = Vec::new();
    collect_style_issues(&mut issues, style, "style.");
    collect_profile_issues(&mut issues, profile, "profile.");
    if !profile.target.is_print() {
        check_non_print_physical_units(&mut issues, style, "style.");
    }
    finish(issues)
}

fn finish(issues: Vec<ValidationIssue>) -> Result<(), ValidationError> {
    if issues.is_empty() {
        Ok(())
    } else {
        Err(ValidationError { issues })
    }
}

fn check_schema_version(issues: &mut Vec<ValidationIssue>, version: u32) {
    if version != SCHEMA_VERSION {
        issues.push(ValidationIssue::new(
            "schema_version",
            format!("must be {SCHEMA_VERSION}, got {version}"),
        ));
    }
}

fn collect_profile_issues(issues: &mut Vec<ValidationIssue>, profile: &ProfileBody, prefix: &str) {
    let p = |name: &str| format!("{prefix}{name}");

    match &profile.target {
        TargetConfig::Print(t) => {
            if !t.dpi.is_finite() || t.dpi <= 0.0 {
                issues.push(ValidationIssue::new(
                    p("target.dpi"),
                    "must be greater than 0",
                ));
            }
            if !t.min_effective_dpi.is_finite() || t.min_effective_dpi <= 0.0 {
                issues.push(ValidationIssue::new(
                    p("target.min_effective_dpi"),
                    "must be greater than 0",
                ));
            }
            let has_fixed = t.width_mm.is_some() || t.height_mm.is_some();
            let has_aspect =
                t.aspect.is_some() || t.long_edge_mm.is_some() || t.short_edge_mm.is_some();
            match (has_fixed, has_aspect) {
                (true, true) => {
                    issues.push(ValidationIssue::new(
                        p("target"),
                        "cannot mix fixed paper size (width_mm/height_mm) with aspect/edge sizing",
                    ));
                }
                (false, false) => {
                    issues.push(ValidationIssue::new(
                        p("target"),
                        "print target requires either width_mm+height_mm or aspect with long_edge_mm/short_edge_mm",
                    ));
                }
                (true, false) => {
                    match (t.width_mm, t.height_mm) {
                        (Some(w), Some(h)) => {
                            if !w.is_finite() || w <= 0.0 {
                                issues.push(ValidationIssue::new(
                                    p("target.width_mm"),
                                    "must be greater than 0",
                                ));
                            }
                            if !h.is_finite() || h <= 0.0 {
                                issues.push(ValidationIssue::new(
                                    p("target.height_mm"),
                                    "must be greater than 0",
                                ));
                            }
                        }
                        _ => {
                            issues.push(ValidationIssue::new(
                                p("target"),
                                "fixed print paper size requires both width_mm and height_mm",
                            ));
                        }
                    }
                }
                (false, true) => {
                    if t.aspect.is_none() {
                        issues.push(ValidationIssue::new(
                            p("target.aspect"),
                            "required when using long_edge_mm or short_edge_mm",
                        ));
                    }
                    match (t.long_edge_mm, t.short_edge_mm) {
                        (Some(v), None) => {
                            if !v.is_finite() || v <= 0.0 {
                                issues.push(ValidationIssue::new(
                                    p("target.long_edge_mm"),
                                    "must be greater than 0",
                                ));
                            }
                        }
                        (None, Some(v)) => {
                            if !v.is_finite() || v <= 0.0 {
                                issues.push(ValidationIssue::new(
                                    p("target.short_edge_mm"),
                                    "must be greater than 0",
                                ));
                            }
                        }
                        (Some(_), Some(_)) => {
                            issues.push(ValidationIssue::new(
                                p("target"),
                                "specify only one of long_edge_mm or short_edge_mm",
                            ));
                        }
                        (None, None) => {
                            issues.push(ValidationIssue::new(
                                p("target"),
                                "aspect print sizing requires either long_edge_mm or short_edge_mm",
                            ));
                        }
                    }
                }
            }
        }
        TargetConfig::Social(t) => {
            if t.max_long_edge_px == 0 {
                issues.push(ValidationIssue::new(
                    p("target.max_long_edge_px"),
                    "must be greater than 0",
                ));
            }
            if let Some(kb) = t.max_file_size_kb {
                if kb == 0 {
                    issues.push(ValidationIssue::new(
                        p("target.max_file_size_kb"),
                        "must be greater than 0",
                    ));
                }
            }
            if !(1..=100).contains(&t.min_quality) {
                issues.push(ValidationIssue::new(
                    p("target.min_quality"),
                    "must be between 1 and 100",
                ));
            }
        }
        TargetConfig::Video(t) => {
            if t.width_px == 0 {
                issues.push(ValidationIssue::new(
                    p("target.width_px"),
                    "must be greater than 0",
                ));
            }
            if t.height_px == 0 {
                issues.push(ValidationIssue::new(
                    p("target.height_px"),
                    "must be greater than 0",
                ));
            }
        }
        TargetConfig::Original(_) => {}
    }

    if profile.color.effective_icc_policy(&profile.target) == IccPolicy::Custom {
        let missing = profile
            .color
            .icc_profile_path
            .as_deref()
            .map(str::trim)
            .is_none_or(str::is_empty);
        if missing {
            issues.push(ValidationIssue::new(
                p("color.icc_profile_path"),
                "required when color.icc_policy is 'custom'",
            ));
        }
    }

    if !(1..=100).contains(&profile.export.quality) {
        issues.push(ValidationIssue::new(
            p("export.quality"),
            "must be between 1 and 100",
        ));
    }
}

fn collect_style_issues(issues: &mut Vec<ValidationIssue>, style: &StyleBody, prefix: &str) {
    let p = |name: &str| format!("{prefix}{name}");

    check_non_negative(issues, &p("frame.padding.top"), &style.frame.padding.top);
    check_non_negative(issues, &p("frame.padding.right"), &style.frame.padding.right);
    check_non_negative(
        issues,
        &p("frame.padding.bottom"),
        &style.frame.padding.bottom,
    );
    check_non_negative(issues, &p("frame.padding.left"), &style.frame.padding.left);

    match &style.background {
        BackgroundConfig::Solid(solid) => {
            check_color(issues, &p("background.color"), &solid.color, false);
        }
        BackgroundConfig::BlurredPhoto(blurred) => {
            check_non_negative(issues, &p("background.blur_radius"), &blurred.blur_radius);
            if !blurred.extra_scale.is_finite() || blurred.extra_scale < 1.0 {
                issues.push(ValidationIssue::new(
                    p("background.extra_scale"),
                    "must be >= 1.0",
                ));
            }
            if !blurred.opacity.is_finite() || !(0.0..=1.0).contains(&blurred.opacity) {
                issues.push(ValidationIssue::new(
                    p("background.opacity"),
                    "must be between 0.0 and 1.0",
                ));
            }
            check_color(
                issues,
                &p("background.fallback_color"),
                &blurred.fallback_color,
                false,
            );
        }
    }

    check_non_negative(issues, &p("photo.corner_radius"), &style.photo.corner_radius);
    check_finite(issues, &p("photo.shadow.offset_x"), &style.photo.shadow.offset_x);
    check_finite(issues, &p("photo.shadow.offset_y"), &style.photo.shadow.offset_y);
    check_non_negative(
        issues,
        &p("photo.shadow.blur_radius"),
        &style.photo.shadow.blur_radius,
    );
    check_color(issues, &p("photo.shadow.color"), &style.photo.shadow.color, true);

    let mut seen_ids = HashSet::new();
    for (idx, element) in style.elements.iter().enumerate() {
        let ep = |name: &str| format!("{prefix}elements[{idx}].{name}");
        if let Some(id) = element.id() {
            if !id.trim().is_empty() && !seen_ids.insert(id.to_string()) {
                issues.push(ValidationIssue::new(
                    ep("id"),
                    format!("duplicate element id '{id}'"),
                ));
            }
        }
        match element {
            ElementConfig::Text(el) => {
                check_finite(issues, &ep("offset.x"), &el.offset.x);
                check_finite(issues, &ep("offset.y"), &el.offset.y);
                if el.font_family.trim().is_empty() {
                    issues.push(ValidationIssue::new(
                        ep("font_family"),
                        "must not be empty",
                    ));
                }
                if !(100..=900).contains(&el.font_weight) {
                    issues.push(ValidationIssue::new(
                        ep("font_weight"),
                        "must be between 100 and 900",
                    ));
                }
                check_positive(issues, &ep("font_size"), &el.font_size);
                check_color(issues, &ep("color"), &el.color, true);
                if !el.line_height.is_finite() || el.line_height <= 0.0 {
                    issues.push(ValidationIssue::new(
                        ep("line_height"),
                        "must be greater than 0",
                    ));
                }
                check_finite(issues, &ep("letter_spacing"), &el.letter_spacing);
                if let Some(shadow) = &el.shadow {
                    check_finite(issues, &ep("shadow.offset_x"), &shadow.offset_x);
                    check_finite(issues, &ep("shadow.offset_y"), &shadow.offset_y);
                    check_non_negative(issues, &ep("shadow.blur_radius"), &shadow.blur_radius);
                    check_color(issues, &ep("shadow.color"), &shadow.color, true);
                }
                if let Some(backdrop) = &el.backdrop {
                    check_non_negative(issues, &ep("backdrop.padding_x"), &backdrop.padding_x);
                    check_non_negative(issues, &ep("backdrop.padding_y"), &backdrop.padding_y);
                    check_non_negative(issues, &ep("backdrop.blur_radius"), &backdrop.blur_radius);
                    check_color(issues, &ep("backdrop.color"), &backdrop.color, true);
                }
                if let Some(stroke) = &el.stroke {
                    check_non_negative(issues, &ep("stroke.width"), &stroke.width);
                    check_non_negative(issues, &ep("stroke.blur_radius"), &stroke.blur_radius);
                    check_color(issues, &ep("stroke.color"), &stroke.color, true);
                }
                if el.missing_field_policy == MissingFieldPolicy::Omit && el.template.is_empty() {
                    issues.push(ValidationIssue::new(ep("template"), "must not be empty"));
                }
            }
            ElementConfig::Logo(el) => {
                check_finite(issues, &ep("offset.x"), &el.offset.x);
                check_finite(issues, &ep("offset.y"), &el.offset.y);
                if el.source.trim().is_empty() {
                    issues.push(ValidationIssue::new(ep("source"), "must not be empty"));
                }
                check_positive(issues, &ep("height"), &el.height);
                if let Some(tint) = &el.tint {
                    check_color(issues, &ep("tint"), tint, true);
                }
            }
            ElementConfig::Divider(el) => {
                check_finite(issues, &ep("offset.x"), &el.offset.x);
                check_finite(issues, &ep("offset.y"), &el.offset.y);
                check_positive(issues, &ep("length"), &el.length);
                check_positive(issues, &ep("thickness"), &el.thickness);
                check_color(issues, &ep("color"), &el.color, true);
            }
        }
    }
}

fn collect_job_issues(issues: &mut Vec<ValidationIssue>, job: &JobDocument) {
    if job.io.input.trim().is_empty() {
        issues.push(ValidationIssue::new("io.input", "must not be empty"));
    }
    if job.io.output.trim().is_empty() {
        issues.push(ValidationIssue::new("io.output", "must not be empty"));
    }
    if job.io.filename_template.trim().is_empty() {
        issues.push(ValidationIssue::new(
            "io.filename_template",
            "must not be empty",
        ));
    }

    match &job.style {
        StyleRef::NameOrPath(name) if name.trim().is_empty() => {
            issues.push(ValidationIssue::new("style", "must not be empty"));
        }
        StyleRef::NameOrPath(_) => {}
        StyleRef::Inline(style) => collect_style_issues(issues, style, "style."),
    }

    if job.profiles.is_empty() {
        issues.push(ValidationIssue::new(
            "profiles",
            "must contain at least one profile",
        ));
    }
    for (idx, profile_ref) in job.profiles.iter().enumerate() {
        match profile_ref {
            ProfileRef::NameOrPath(name) if name.trim().is_empty() => {
                issues.push(ValidationIssue::new(
                    format!("profiles[{idx}]"),
                    "must not be empty",
                ));
            }
            ProfileRef::NameOrPath(_) => {}
            ProfileRef::Inline(profile) => {
                collect_profile_issues(issues, profile, &format!("profiles[{idx}]."));
            }
        }
    }
}

fn check_non_print_physical_units(
    issues: &mut Vec<ValidationIssue>,
    style: &StyleBody,
    prefix: &str,
) {
    let check = |issues: &mut Vec<ValidationIssue>, field: String, len: &Length| {
        if len.is_physical() {
            issues.push(ValidationIssue::new(
                field,
                format!(
                    "unit '{}' is only allowed in print mode; use 'ratio' or 'px'",
                    len.unit
                ),
            ));
        }
    };

    check(
        issues,
        format!("{prefix}frame.padding.top"),
        &style.frame.padding.top,
    );
    check(
        issues,
        format!("{prefix}frame.padding.right"),
        &style.frame.padding.right,
    );
    check(
        issues,
        format!("{prefix}frame.padding.bottom"),
        &style.frame.padding.bottom,
    );
    check(
        issues,
        format!("{prefix}frame.padding.left"),
        &style.frame.padding.left,
    );

    if let BackgroundConfig::BlurredPhoto(b) = &style.background {
        check(
            issues,
            format!("{prefix}background.blur_radius"),
            &b.blur_radius,
        );
    }

    check(
        issues,
        format!("{prefix}photo.corner_radius"),
        &style.photo.corner_radius,
    );
    check(
        issues,
        format!("{prefix}photo.shadow.offset_x"),
        &style.photo.shadow.offset_x,
    );
    check(
        issues,
        format!("{prefix}photo.shadow.offset_y"),
        &style.photo.shadow.offset_y,
    );
    check(
        issues,
        format!("{prefix}photo.shadow.blur_radius"),
        &style.photo.shadow.blur_radius,
    );

    for (idx, element) in style.elements.iter().enumerate() {
        let ep = |name: &str| format!("{prefix}elements[{idx}].{name}");
        match element {
            ElementConfig::Text(el) => {
                check(issues, ep("offset.x"), &el.offset.x);
                check(issues, ep("offset.y"), &el.offset.y);
                check(issues, ep("font_size"), &el.font_size);
                check(issues, ep("letter_spacing"), &el.letter_spacing);
                if let Some(shadow) = &el.shadow {
                    check(issues, ep("shadow.offset_x"), &shadow.offset_x);
                    check(issues, ep("shadow.offset_y"), &shadow.offset_y);
                    check(issues, ep("shadow.blur_radius"), &shadow.blur_radius);
                }
                if let Some(backdrop) = &el.backdrop {
                    check(issues, ep("backdrop.padding_x"), &backdrop.padding_x);
                    check(issues, ep("backdrop.padding_y"), &backdrop.padding_y);
                    check(issues, ep("backdrop.blur_radius"), &backdrop.blur_radius);
                }
                if let Some(stroke) = &el.stroke {
                    check(issues, ep("stroke.width"), &stroke.width);
                    check(issues, ep("stroke.blur_radius"), &stroke.blur_radius);
                }
            }
            ElementConfig::Logo(el) => {
                check(issues, ep("offset.x"), &el.offset.x);
                check(issues, ep("offset.y"), &el.offset.y);
                check(issues, ep("height"), &el.height);
            }
            ElementConfig::Divider(el) => {
                check(issues, ep("offset.x"), &el.offset.x);
                check(issues, ep("offset.y"), &el.offset.y);
                check(issues, ep("length"), &el.length);
                check(issues, ep("thickness"), &el.thickness);
            }
        }
    }
}

fn check_color(issues: &mut Vec<ValidationIssue>, field: &str, color: &Color, allow_alpha: bool) {
    if let Err(msg) = color.parse_rgba() {
        issues.push(ValidationIssue::new(field, msg));
        return;
    }
    if !allow_alpha && color.has_alpha() {
        issues.push(ValidationIssue::new(
            field,
            format!(
                "color '{}' must not include an alpha channel (#RRGGBB required)",
                color.as_str()
            ),
        ));
    }
}

fn check_finite(issues: &mut Vec<ValidationIssue>, field: &str, length: &Length) {
    if !length.value.is_finite() {
        issues.push(ValidationIssue::new(field, "must be a finite number"));
    }
}

fn check_non_negative(issues: &mut Vec<ValidationIssue>, field: &str, length: &Length) {
    if !length.value.is_finite() || length.value < 0.0 {
        issues.push(ValidationIssue::new(field, "must be >= 0"));
    }
}

fn check_positive(issues: &mut Vec<ValidationIssue>, field: &str, length: &Length) {
    if !length.value.is_finite() || length.value <= 0.0 {
        issues.push(ValidationIssue::new(field, "must be greater than 0"));
    }
}
