use std::fs;
use std::process::Command;

fn colophon_bin() -> &'static str {
    env!("CARGO_BIN_EXE_colophon")
}

#[test]
fn presets_lists_builtin_styles_and_profiles() {
    let output = Command::new(colophon_bin())
        .arg("presets")
        .output()
        .expect("run presets");
    assert!(output.status.success());
    let stdout = String::from_utf8_lossy(&output.stdout);
    assert!(stdout.contains("gallery-bottom-bar"));
    assert!(stdout.contains("postcard-date-overlay"));
    assert!(stdout.contains("print-4x6-300dpi"));
    assert!(stdout.contains("print-canon-kp108in-300dpi"));
    assert!(stdout.contains("social-2048-srgb"));
    assert!(stdout.contains("video-4k-16x9"));
}

#[test]
fn validate_accepts_kp108in_preset_toml_files() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR")).join("../..");
    let profile_path = root.join("presets/print-canon-kp108in-300dpi.toml");
    let style_path = root.join("presets/postcard-date-overlay.toml");
    let job_path = root.join("presets/job-canon-kp108in.toml");

    let profile_ok = Command::new(colophon_bin())
        .args([
            "validate",
            profile_path.to_str().unwrap(),
            "--style",
            style_path.to_str().unwrap(),
        ])
        .output()
        .expect("validate kp108in profile");
    assert!(
        profile_ok.status.success(),
        "stderr: {}",
        String::from_utf8_lossy(&profile_ok.stderr)
    );

    let style_ok = Command::new(colophon_bin())
        .args([
            "validate",
            style_path.to_str().unwrap(),
            "--profile",
            profile_path.to_str().unwrap(),
        ])
        .output()
        .expect("validate postcard style");
    assert!(
        style_ok.status.success(),
        "stderr: {}",
        String::from_utf8_lossy(&style_ok.stderr)
    );

    let job_ok = Command::new(colophon_bin())
        .args(["validate", job_path.to_str().unwrap()])
        .output()
        .expect("validate kp108in job");
    assert!(
        job_ok.status.success(),
        "stderr: {}",
        String::from_utf8_lossy(&job_ok.stderr)
    );
}

#[test]
fn inspect_layout_outputs_json_for_print_profile() {
    let output = Command::new(colophon_bin())
        .args([
            "inspect-layout",
            "--width",
            "6000",
            "--height",
            "4000",
            "--style",
            "gallery-bottom-bar",
            "--profile",
            "print-4x6-300dpi",
            "--json",
        ])
        .output()
        .expect("run inspect-layout");
    assert!(output.status.success(), "stderr: {}", String::from_utf8_lossy(&output.stderr));
    let json: serde_json::Value =
        serde_json::from_slice(&output.stdout).expect("parse inspect-layout json");
    assert_eq!(json["canvas_width"], 1800);
    assert_eq!(json["canvas_height"], 1200);
    assert_eq!(json["target_dpi"], 300.0);
}

#[test]
fn validate_accepts_valid_and_rejects_invalid_toml() {
    let temp_dir = std::env::temp_dir();
    let valid_path = temp_dir.join("colophon_cli_valid_profile.toml");
    let invalid_path = temp_dir.join("colophon_cli_invalid_profile.toml");

    fs::write(
        &valid_path,
        r#"
schema_version = 2
kind = "profile"

[target]
mode = "video"
width_px = 3840
height_px = 2160
"#,
    )
    .expect("write valid file");

    let ok = Command::new(colophon_bin())
        .args(["validate", valid_path.to_str().unwrap()])
        .output()
        .expect("run validate ok");
    assert!(ok.status.success());
    assert!(String::from_utf8_lossy(&ok.stdout).contains("Config OK"));

    fs::write(
        &invalid_path,
        r#"
schema_version = 2
kind = "profile"

[target]
mode = "video"
width_px = 0
height_px = 2160
"#,
    )
    .expect("write invalid file");

    let bad = Command::new(colophon_bin())
        .args(["validate", invalid_path.to_str().unwrap()])
        .output()
        .expect("run validate bad");
    assert_eq!(bad.status.code(), Some(2));
    assert!(String::from_utf8_lossy(&bad.stderr).contains("target.width_px"));

    let _ = fs::remove_file(valid_path);
    let _ = fs::remove_file(invalid_path);
}

#[test]
fn render_and_run_commands_export_expected_outputs() {
    let fixture = std::path::Path::new(env!("CARGO_MANIFEST_DIR"))
        .join("../../tests/fixtures/sample_exif.jpg");
    let temp_dir = std::env::temp_dir().join("colophon_cli_render_batch_test");
    let _ = fs::remove_dir_all(&temp_dir);
    let input_dir = temp_dir.join("in");
    let output_dir = temp_dir.join("out");
    fs::create_dir_all(&input_dir).expect("create input_dir");
    fs::create_dir_all(&output_dir).expect("create output_dir");
    fs::copy(&fixture, input_dir.join("sample.jpg")).expect("copy fixture");

    let single_out = temp_dir.join("single.jpeg");
    let render = Command::new(colophon_bin())
        .args([
            "render",
            "--input",
            fixture.to_str().unwrap(),
            "--output",
            single_out.to_str().unwrap(),
            "--style",
            "gallery-bottom-bar",
            "--profile",
            "print-4x6-300dpi",
            "--overwrite",
            "--json",
        ])
        .output()
        .expect("run render");
    assert!(
        render.status.success(),
        "stderr: {}",
        String::from_utf8_lossy(&render.stderr)
    );
    let json: serde_json::Value = serde_json::from_slice(&render.stdout).expect("render json");
    assert_eq!(json["layout"]["canvas_width"], 1800);
    assert!(single_out.is_file());

    let dry = Command::new(colophon_bin())
        .args([
            "run",
            "--input",
            input_dir.to_str().unwrap(),
            "--output",
            output_dir.to_str().unwrap(),
            "--style",
            "minimal-white",
            "--profile",
            "social-2048-srgb",
            "--profile",
            "video-4k-16x9",
            "--dry-run",
        ])
        .output()
        .expect("run dry");
    assert!(dry.status.success());
    assert!(String::from_utf8_lossy(&dry.stdout).contains("2 planned, 0 written"));

    let run = Command::new(colophon_bin())
        .args([
            "run",
            "--input",
            input_dir.to_str().unwrap(),
            "--output",
            output_dir.to_str().unwrap(),
            "--style",
            "minimal-white",
            "--profile",
            "social-2048-srgb",
            "--profile",
            "video-4k-16x9",
            "--overwrite",
        ])
        .output()
        .expect("run batch");
    assert!(
        run.status.success(),
        "stdout: {}\nstderr: {}",
        String::from_utf8_lossy(&run.stdout),
        String::from_utf8_lossy(&run.stderr)
    );
    assert!(String::from_utf8_lossy(&run.stdout).contains("2 succeeded, 0 failed"));
    assert!(output_dir.join("sample_social-2048-srgb.jpeg").is_file());
    assert!(output_dir.join("sample_video-4k-16x9.png").is_file());

    let custom_out = temp_dir.join("custom_vars.jpeg");
    let custom_render = Command::new(colophon_bin())
        .args([
            "render",
            "--input",
            fixture.to_str().unwrap(),
            "--output",
            custom_out.to_str().unwrap(),
            "--style",
            "gallery-bottom-bar",
            "--profile",
            "social-2048-srgb",
            "--set",
            "title=Hello Colophon",
            "--logos-dir",
            temp_dir.to_str().unwrap(),
            "--overwrite",
        ])
        .output()
        .expect("run render with custom vars");
    assert!(
        custom_render.status.success(),
        "stderr: {}",
        String::from_utf8_lossy(&custom_render.stderr)
    );
    assert!(custom_out.is_file());

    let _ = fs::remove_dir_all(temp_dir);
}
