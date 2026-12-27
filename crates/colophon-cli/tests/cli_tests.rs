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
    assert!(stdout.contains("print-4x6-300dpi"));
    assert!(stdout.contains("social-2048-srgb"));
    assert!(stdout.contains("video-4k-16x9"));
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
