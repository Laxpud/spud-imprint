use std::path::PathBuf;
use std::process::ExitCode;

use clap::{Parser, Subcommand};
use colophon_core::{
    load_document_from_path, resolve_profile, resolve_style, solve_layout, validate_document,
    validate_pair, ConfigDocument, ProfileRef, StyleRef,
};

#[derive(Debug, Parser)]
#[command(
    name = "colophon",
    version,
    about = "Native CLI for Laxpud Colophon (v2 schema, validation, and layout solver)"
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
