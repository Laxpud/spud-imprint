use std::collections::BTreeMap;
use std::path::{Path, PathBuf};
use std::process::ExitCode;

use clap::{Parser, Subcommand};
use colophon_core::{
    collect_input_images, load_document_from_path, render_single_with_options, resolve_profile,
    resolve_style, run_batch_with_options, solve_layout, validate_document, validate_pair,
    ConfigDocument, ProfileBody, ProfileRef, RenderOptions, StyleRef,
};

#[derive(Debug, Parser)]
#[command(
    name = "colophon",
    version,
    about = "Native CLI for Laxpud Colophon (v2 schema, validation, layout, and rendering)"
)]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Debug, Subcommand)]
enum Commands {
    /// List built-in style and output profile presets.
    Presets,
    /// Validate a v2 TOML/JSON config file (and cross-check references when applicable).
    Validate {
        /// Path to a style, profile, or job config file (.toml or .json).
        path: PathBuf,
        /// Optional style preset name or path to cross-check against a profile file.
        #[arg(long)]
        style: Option<String>,
        /// Optional profile preset name or path to cross-check against a style file.
        #[arg(long)]
        profile: Option<String>,
    },
    /// Solve and inspect the final canvas layout for given source image dimensions.
    InspectLayout {
        /// Source image width in pixels.
        #[arg(long)]
        width: u32,
        /// Source image height in pixels.
        #[arg(long)]
        height: u32,
        /// Style preset name or path to a v2 style config file.
        #[arg(long)]
        style: String,
        /// Profile preset name or path to a v2 profile config file.
        #[arg(long)]
        profile: String,
        /// Emit machine-readable JSON output.
        #[arg(long)]
        json: bool,
    },
    /// Render a single image using a v2 style and output profile.
    Render {
        /// Input image file path.
        #[arg(short, long)]
        input: PathBuf,
        /// Output image file path (extension is normalized to the profile export format).
        #[arg(short, long)]
        output: PathBuf,
        /// Style preset name or path to a v2 style config file.
        #[arg(long)]
        style: String,
        /// Profile preset name or path to a v2 profile config file.
        #[arg(long)]
        profile: String,
        /// Custom template variable (KEY=VALUE, repeatable) for {custom.KEY} placeholders.
        #[arg(long = "set")]
        custom_vars: Vec<String>,
        /// Directory to search for SVG brand logos (repeatable).
        #[arg(long = "logos-dir")]
        logo_dirs: Vec<PathBuf>,
        /// Overwrite existing output file.
        #[arg(long)]
        overwrite: bool,
        /// Emit machine-readable JSON report.
        #[arg(long)]
        json: bool,
    },
    /// Batch render one or more profiles from a job file or direct CLI arguments.
    Run {
        /// Path to a v2 job config file (.toml or .json).
        #[arg(long)]
        job: Option<PathBuf>,
        /// Input image file or directory (overrides job io.input).
        #[arg(short, long)]
        input: Option<PathBuf>,
        /// Output directory (overrides job io.output).
        #[arg(short, long)]
        output: Option<PathBuf>,
        /// Style preset name or path (required when --job is omitted).
        #[arg(long)]
        style: Option<String>,
        /// Output profile preset name or path (repeatable; required when --job is omitted).
        #[arg(long = "profile")]
        profiles: Vec<String>,
        /// Output filename template (supports {stem}, {profile}, {ext}).
        #[arg(long)]
        filename_template: Option<String>,
        /// Custom template variable (KEY=VALUE, repeatable) for {custom.KEY} placeholders.
        #[arg(long = "set")]
        custom_vars: Vec<String>,
        /// Directory to search for SVG brand logos (repeatable).
        #[arg(long = "logos-dir")]
        logo_dirs: Vec<PathBuf>,
        /// List planned outputs without writing files.
        #[arg(long)]
        dry_run: bool,
        /// Overwrite existing output files.
        #[arg(long)]
        overwrite: bool,
    },
}

fn main() -> ExitCode {
    let cli = Cli::parse();
    match cli.command {
        Commands::Presets => run_presets(),
        Commands::Validate {
            path,
            style,
            profile,
        } => run_validate(path, style, profile),
        Commands::InspectLayout {
            width,
            height,
            style,
            profile,
            json,
        } => run_inspect_layout(width, height, style, profile, json),
        Commands::Render {
            input,
            output,
            style,
            profile,
            custom_vars,
            logo_dirs,
            overwrite,
            json,
        } => run_render(input, output, style, profile, custom_vars, logo_dirs, overwrite, json),
        Commands::Run {
            job,
            input,
            output,
            style,
            profiles,
            filename_template,
            custom_vars,
            logo_dirs,
            dry_run,
            overwrite,
        } => run_batch_cmd(
            job,
            input,
            output,
            style,
            profiles,
            filename_template,
            custom_vars,
            logo_dirs,
            dry_run,
            overwrite,
        ),
    }
}

fn run_presets() -> ExitCode {
    println!("[styles]");
    for preset in colophon_core::list_builtin_styles() {
        println!("  {:<22} {}", preset.id, preset.name);
    }
    println!();
    println!("[profiles]");
    for preset in colophon_core::list_builtin_profiles() {
        println!("  {:<22} {}", preset.id, preset.name);
    }
    ExitCode::SUCCESS
}

fn run_validate(path: PathBuf, style_arg: Option<String>, profile_arg: Option<String>) -> ExitCode {
    let doc = match load_document_from_path(&path) {
        Ok(doc) => doc,
        Err(err) => {
            eprintln!("Config load error: {err}");
            return ExitCode::from(2);
        }
    };

    if let Err(err) = validate_document(&doc) {
        eprint!("{err}");
        return ExitCode::from(2);
    }

    match &doc {
        ConfigDocument::Job(job) => {
            let style = match resolve_style(&job.style) {
                Ok(s) => s,
                Err(err) => {
                    eprintln!("Config error: {err}");
                    return ExitCode::from(2);
                }
            };
            for (idx, profile_ref) in job.profiles.iter().enumerate() {
                let profile = match resolve_profile(profile_ref) {
                    Ok(p) => p,
                    Err(err) => {
                        eprintln!("Config error (profiles[{idx}]): {err}");
                        return ExitCode::from(2);
                    }
                };
                if let Err(err) = validate_pair(&style, &profile) {
                    eprint!("Invalid job combination for profiles[{idx}]:\n{err}");
                    return ExitCode::from(2);
                }
            }
        }
        ConfigDocument::Style(style_doc) => {
            if let Some(profile_name) = profile_arg {
                let profile = match resolve_profile(&ProfileRef::NameOrPath(profile_name)) {
                    Ok(p) => p,
                    Err(err) => {
                        eprintln!("Config error: {err}");
                        return ExitCode::from(2);
                    }
                };
                if let Err(err) = validate_pair(&style_doc.body(), &profile) {
                    eprint!("{err}");
                    return ExitCode::from(2);
                }
            }
        }
        ConfigDocument::Profile(profile_doc) => {
            if let Some(style_name) = style_arg {
                let style = match resolve_style(&StyleRef::NameOrPath(style_name)) {
                    Ok(s) => s,
                    Err(err) => {
                        eprintln!("Config error: {err}");
                        return ExitCode::from(2);
                    }
                };
                if let Err(err) = validate_pair(&style, &profile_doc.body()) {
                    eprint!("{err}");
                    return ExitCode::from(2);
                }
            }
        }
    }

    println!("Config OK");
    ExitCode::SUCCESS
}

fn run_inspect_layout(
    width: u32,
    height: u32,
    style_name: String,
    profile_name: String,
    as_json: bool,
) -> ExitCode {
    let style = match resolve_style(&StyleRef::NameOrPath(style_name)) {
        Ok(s) => s,
        Err(err) => {
            eprintln!("Config error: {err}");
            return ExitCode::from(2);
        }
    };
    let profile = match resolve_profile(&ProfileRef::NameOrPath(profile_name)) {
        Ok(p) => p,
        Err(err) => {
            eprintln!("Config error: {err}");
            return ExitCode::from(2);
        }
    };

    let layout = match solve_layout(width, height, &style, &profile) {
        Ok(layout) => layout,
        Err(err) => {
            eprintln!("Layout error: {err}");
            return ExitCode::from(2);
        }
    };

    if as_json {
        match serde_json::to_string_pretty(&layout) {
            Ok(text) => println!("{text}"),
            Err(err) => {
                eprintln!("Serialization error: {err}");
                return ExitCode::from(2);
            }
        }
        return ExitCode::SUCCESS;
    }

    println!("Canvas: {}x{} px", layout.canvas_width, layout.canvas_height);
    println!(
        "Photo:  x={}, y={}, {}x{} px",
        layout.photo_rect.x, layout.photo_rect.y, layout.photo_rect.width, layout.photo_rect.height
    );
    println!(
        "Bars:   top={}px, right={}px, bottom={}px, left={}px",
        layout.top_bar.height, layout.right_bar.width, layout.bottom_bar.height, layout.left_bar.width
    );
    if let Some(dpi) = layout.target_dpi {
        println!("Target DPI: {dpi:.1}");
    }
    if let Some(eff_dpi) = layout.effective_dpi {
        println!("Effective DPI: {eff_dpi:.1}");
    }
    for warning in &layout.warnings {
        println!("WARN: {}", warning.message);
    }

    ExitCode::SUCCESS
}

#[allow(clippy::too_many_arguments)]
fn run_render(
    input: PathBuf,
    output: PathBuf,
    style_name: String,
    profile_name: String,
    custom_var_args: Vec<String>,
    logo_dirs: Vec<PathBuf>,
    overwrite: bool,
    as_json: bool,
) -> ExitCode {
    let custom_vars = match parse_custom_vars(&custom_var_args) {
        Ok(map) => map,
        Err(err) => {
            eprintln!("Config error: {err}");
            return ExitCode::from(2);
        }
    };

    let style = match resolve_style(&StyleRef::NameOrPath(style_name)) {
        Ok(s) => s,
        Err(err) => {
            eprintln!("Config error: {err}");
            return ExitCode::from(2);
        }
    };
    let profile = match resolve_profile(&ProfileRef::NameOrPath(profile_name)) {
        Ok(p) => p,
        Err(err) => {
            eprintln!("Config error: {err}");
            return ExitCode::from(2);
        }
    };
    if let Err(err) = validate_pair(&style, &profile) {
        eprint!("{err}");
        return ExitCode::from(2);
    }

    let options = RenderOptions {
        overwrite,
        custom_vars,
        logo_search_dirs: logo_dirs,
    };

    let report = match render_single_with_options(&input, &output, &style, &profile, &options) {
        Ok(r) => r,
        Err(err) => {
            eprintln!("ERR {}: {err}", input.display());
            return ExitCode::from(1);
        }
    };

    if as_json {
        match serde_json::to_string_pretty(&report) {
            Ok(text) => println!("{text}"),
            Err(err) => {
                eprintln!("Serialization error: {err}");
                return ExitCode::from(1);
            }
        }
        return ExitCode::SUCCESS;
    }

    let kb = (report.bytes_written as u64).div_ceil(1024);
    println!(
        "OK  {} -> {} ({}x{}, {} KB)",
        report.source.display(),
        report.output.display(),
        report.layout.canvas_width,
        report.layout.canvas_height,
        kb
    );
    for warning in &report.warnings {
        println!("WARN: {}", warning.message);
    }
    ExitCode::SUCCESS
}

#[allow(clippy::too_many_arguments)]
fn run_batch_cmd(
    job_path: Option<PathBuf>,
    input_override: Option<PathBuf>,
    output_override: Option<PathBuf>,
    style_arg: Option<String>,
    profile_args: Vec<String>,
    filename_template_arg: Option<String>,
    custom_var_args: Vec<String>,
    logo_dirs: Vec<PathBuf>,
    dry_run: bool,
    overwrite_arg: bool,
) -> ExitCode {
    let custom_vars = match parse_custom_vars(&custom_var_args) {
        Ok(map) => map,
        Err(err) => {
            eprintln!("Config error: {err}");
            return ExitCode::from(2);
        }
    };

    let (input_path, output_dir, style, profiles, filename_template, overwrite) =
        if let Some(path) = job_path {
            let doc = match load_document_from_path(&path) {
                Ok(doc) => doc,
                Err(err) => {
                    eprintln!("Config load error: {err}");
                    return ExitCode::from(2);
                }
            };
            if let Err(err) = validate_document(&doc) {
                eprint!("{err}");
                return ExitCode::from(2);
            }
            let ConfigDocument::Job(job) = doc else {
                eprintln!("Config error: '{}' is not a job document", path.display());
                return ExitCode::from(2);
            };
            let style = match resolve_style(&job.style) {
                Ok(s) => s,
                Err(err) => {
                    eprintln!("Config error: {err}");
                    return ExitCode::from(2);
                }
            };
            let mut resolved_profiles = Vec::with_capacity(job.profiles.len());
            for (idx, p_ref) in job.profiles.iter().enumerate() {
                let p = match resolve_profile(p_ref) {
                    Ok(p) => p,
                    Err(err) => {
                        eprintln!("Config error (profiles[{idx}]): {err}");
                        return ExitCode::from(2);
                    }
                };
                let label = profile_label(p_ref, &p, idx);
                resolved_profiles.push((label, p));
            }
            (
                input_override.unwrap_or_else(|| PathBuf::from(job.io.input)),
                output_override.unwrap_or_else(|| PathBuf::from(job.io.output)),
                style,
                resolved_profiles,
                filename_template_arg.unwrap_or(job.io.filename_template),
                overwrite_arg || job.io.overwrite,
            )
        } else {
            let (Some(input), Some(output), Some(style_name)) =
                (input_override, output_override, style_arg)
            else {
                eprintln!("Config error: specify --job or all of --input, --output, --style, and --profile");
                return ExitCode::from(2);
            };
            if profile_args.is_empty() {
                eprintln!("Config error: at least one --profile is required when --job is omitted");
                return ExitCode::from(2);
            }
            let style = match resolve_style(&StyleRef::NameOrPath(style_name)) {
                Ok(s) => s,
                Err(err) => {
                    eprintln!("Config error: {err}");
                    return ExitCode::from(2);
                }
            };
            let mut resolved_profiles = Vec::with_capacity(profile_args.len());
            for (idx, name) in profile_args.into_iter().enumerate() {
                let p_ref = ProfileRef::NameOrPath(name);
                let p = match resolve_profile(&p_ref) {
                    Ok(p) => p,
                    Err(err) => {
                        eprintln!("Config error: {err}");
                        return ExitCode::from(2);
                    }
                };
                let label = profile_label(&p_ref, &p, idx);
                resolved_profiles.push((label, p));
            }
            (
                input,
                output,
                style,
                resolved_profiles,
                filename_template_arg.unwrap_or_else(|| "{stem}_{profile}".to_string()),
                overwrite_arg,
            )
        };

    for (label, profile) in &profiles {
        if let Err(err) = validate_pair(&style, profile) {
            eprint!("Invalid combination for profile '{label}':\n{err}");
            return ExitCode::from(2);
        }
    }

    let inputs = if input_path.is_file() {
        vec![input_path]
    } else {
        match collect_input_images(&input_path) {
            Ok(list) => list,
            Err(err) => {
                eprintln!("Input error: {err}");
                return ExitCode::from(1);
            }
        }
    };

    if inputs.is_empty() {
        println!("No supported images found.");
        return ExitCode::SUCCESS;
    }

    let options = RenderOptions {
        overwrite,
        custom_vars,
        logo_search_dirs: logo_dirs,
    };

    let results = run_batch_with_options(
        &inputs,
        &output_dir,
        &style,
        &profiles,
        &filename_template,
        &options,
        dry_run,
    );

    if dry_run {
        for item in &results {
            println!(
                "DRY {} [{}] -> {}",
                item.source.display(),
                item.profile_id,
                item.output.display()
            );
        }
        println!("Done. {} planned, 0 written.", results.len());
        return ExitCode::SUCCESS;
    }

    let mut failed = 0usize;
    for item in &results {
        if item.ok {
            let report = item.report.as_ref().expect("ok result has report");
            let kb = (report.bytes_written as u64).div_ceil(1024);
            println!(
                "OK  {} [{}] -> {} ({}x{}, {} KB)",
                item.source.display(),
                item.profile_id,
                item.output.display(),
                report.layout.canvas_width,
                report.layout.canvas_height,
                kb
            );
            for warning in &report.warnings {
                println!("WARN: [{}] {}", item.profile_id, warning.message);
            }
        } else {
            failed += 1;
            println!(
                "ERR {} [{}]: {}",
                item.source.display(),
                item.profile_id,
                item.error.as_deref().unwrap_or("unknown error")
            );
        }
    }

    println!(
        "Done. {} succeeded, {} failed.",
        results.len() - failed,
        failed
    );
    if failed > 0 {
        ExitCode::from(1)
    } else {
        ExitCode::SUCCESS
    }
}

fn parse_custom_vars(args: &[String]) -> Result<BTreeMap<String, String>, String> {
    let mut map = BTreeMap::new();
    for entry in args {
        let Some((key, value)) = entry.split_once('=') else {
            return Err(format!("invalid --set value '{entry}': expected KEY=VALUE"));
        };
        let key = key.trim();
        if key.is_empty() {
            return Err(format!("invalid --set value '{entry}': key must not be empty"));
        }
        map.insert(key.to_string(), value.to_string());
    }
    Ok(map)
}

fn profile_label(profile_ref: &ProfileRef, profile: &ProfileBody, idx: usize) -> String {
    if let Some(id) = profile.meta.as_ref().and_then(|m| m.id.clone()) {
        return id;
    }
    match profile_ref {
        ProfileRef::NameOrPath(name) => Path::new(name)
            .file_stem()
            .and_then(|s| s.to_str())
            .unwrap_or("profile")
            .to_string(),
        ProfileRef::Inline(_) => format!("profile-{idx}"),
    }
}
