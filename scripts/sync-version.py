#!/usr/bin/env python3
"""Laxpud Colophon 单一版本源同步与一致性校验脚本。

唯一版本源：`Cargo.toml` 中的 `[workspace.package].version`。
同步派生项：
- `crates/*/Cargo.toml`（校验通过 `version.workspace = true` 继承）
- `app/pubspec.yaml`（格式为 `<semver>+<build_number>`，构建号为正整数）

说明：根目录 `pyproject.toml` 属于已冻结的 `v0.1.0-python-prototype` 基线，不参与本脚本同步。
"""

from __future__ import annotations

import argparse
from pathlib import Path
import re
import sys

SEMVER_RE = re.compile(
    r"^(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)\.(?:0|[1-9]\d*)"
    r"(?:-[0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*)?$"
)
PUBSPEC_VERSION_RE = re.compile(
    r"^(?P<prefix>version:\s*)(?P<semver>[^\s+#]+)(?:\+(?P<build>[^\s#]+))?(?P<suffix>\s*(?:#.*)?)$"
)
WORKSPACE_PACKAGE_HEADER_RE = re.compile(r"^\s*\[workspace\.package\]\s*$")
SECTION_HEADER_RE = re.compile(r"^\s*\[[^\]]+\]\s*$")
TOML_VERSION_LINE_RE = re.compile(
    r'^(?P<prefix>\s*version\s*=\s*")(?P<value>[^"]+)(?P<suffix>"\s*(?:#.*)?)$'
)
WORKSPACE_INHERIT_RE = re.compile(r"^\s*version\.workspace\s*=\s*true\s*(?:#.*)?$")

REPO_ROOT = Path(__file__).resolve().parent.parent
CARGO_TOML = REPO_ROOT / "Cargo.toml"
PUBSPEC_YAML = REPO_ROOT / "app" / "pubspec.yaml"
CRATES_DIR = REPO_ROOT / "crates"


def detect_newline(text: str) -> str:
    """保留原文件换行风格，避免在 Windows/Linux 之间引入无意义 diff。"""
    return "\r\n" if "\r\n" in text else "\n"


def read_workspace_version(cargo_path: Path) -> str:
    """读取 `Cargo.toml` 中 `[workspace.package].version`。"""
    text = cargo_path.read_text(encoding="utf-8")
    in_section = False
    for line in text.splitlines():
        if WORKSPACE_PACKAGE_HEADER_RE.match(line):
            in_section = True
            continue
        if in_section and SECTION_HEADER_RE.match(line):
            break
        if in_section:
            match = TOML_VERSION_LINE_RE.match(line)
            if match:
                return match.group("value").strip()
    raise ValueError(f"Could not find [workspace.package].version in {cargo_path}")


def write_workspace_version(cargo_path: Path, new_version: str) -> bool:
    """更新 `Cargo.toml` 中 `[workspace.package].version`，返回是否发生改动。"""
    raw = cargo_path.read_text(encoding="utf-8")
    newline = detect_newline(raw)
    lines = raw.splitlines()
    in_section = False
    updated = False
    changed = False

    for idx, line in enumerate(lines):
        if WORKSPACE_PACKAGE_HEADER_RE.match(line):
            in_section = True
            continue
        if in_section and SECTION_HEADER_RE.match(line):
            break
        if in_section:
            match = TOML_VERSION_LINE_RE.match(line)
            if match:
                old_value = match.group("value").strip()
                if old_value != new_version:
                    lines[idx] = f"{match.group('prefix')}{new_version}{match.group('suffix')}"
                    changed = True
                updated = True
                break

    if not updated:
        raise ValueError(f"Could not find [workspace.package].version in {cargo_path}")

    if changed:
        trailing = newline if raw.endswith(("\n", "\r\n")) else ""
        cargo_path.write_text(newline.join(lines) + trailing, encoding="utf-8")
    return changed


def read_pubspec_version(pubspec_path: Path) -> tuple[str, str | None]:
    """读取 `app/pubspec.yaml` 的 `(semver, build_number)`。"""
    text = pubspec_path.read_text(encoding="utf-8")
    for line in text.splitlines():
        match = PUBSPEC_VERSION_RE.match(line)
        if match:
            return match.group("semver"), match.group("build")
    raise ValueError(f"Could not find top-level 'version:' in {pubspec_path}")


def write_pubspec_version(pubspec_path: Path, semver: str, build_number: int) -> bool:
    """更新 `app/pubspec.yaml` 的 `version:` 行，返回是否发生改动。"""
    raw = pubspec_path.read_text(encoding="utf-8")
    newline = detect_newline(raw)
    lines = raw.splitlines()
    target = f"{semver}+{build_number}"
    updated = False
    changed = False

    for idx, line in enumerate(lines):
        match = PUBSPEC_VERSION_RE.match(line)
        if match:
            current = match.group("semver")
            if match.group("build") is not None:
                current = f"{current}+{match.group('build')}"
            if current != target:
                lines[idx] = f"{match.group('prefix')}{target}{match.group('suffix')}"
                changed = True
            updated = True
            break

    if not updated:
        raise ValueError(f"Could not find top-level 'version:' in {pubspec_path}")

    if changed:
        trailing = newline if raw.endswith(("\n", "\r\n")) else ""
        pubspec_path.write_text(newline.join(lines) + trailing, encoding="utf-8")
    return changed


def check_member_crates(crates_dir: Path) -> list[str]:
    """校验所有 Rust 工作区子包均通过 `version.workspace = true` 继承版本号。"""
    errors: list[str] = []
    if not crates_dir.is_dir():
        return errors

    for manifest in sorted(crates_dir.glob("*/Cargo.toml")):
        text = manifest.read_text(encoding="utf-8")
        in_package = False
        inherits_workspace = False
        explicit_version: str | None = None
        for line in text.splitlines():
            stripped = line.strip()
            if stripped == "[package]":
                in_package = True
                continue
            if in_package and SECTION_HEADER_RE.match(line):
                break
            if in_package:
                if WORKSPACE_INHERIT_RE.match(line):
                    inherits_workspace = True
                    break
                ver_match = TOML_VERSION_LINE_RE.match(line)
                if ver_match:
                    explicit_version = ver_match.group("value").strip()
        if not inherits_workspace:
            rel = manifest.relative_to(REPO_ROOT).as_posix()
            detail = f"found explicit version '{explicit_version}'" if explicit_version else "missing version.workspace = true"
            errors.append(f"{rel}: must inherit workspace version ({detail})")
    return errors


def validate_semver(version: str, label: str) -> str:
    """校验 SemVer 字符串（允许预发布后缀，不含构建元数据 `+`）。"""
    cleaned = version.strip()
    if not SEMVER_RE.fullmatch(cleaned):
        raise ValueError(
            f"Invalid SemVer for {label}: '{version}' "
            "(expected X.Y.Z or X.Y.Z-prerelease without leading 'v' or '+build')"
        )
    return cleaned


def parse_positive_int(raw: str | None) -> int | None:
    if raw is None or not raw.isdigit():
        return None
    val = int(raw)
    return val if val >= 1 else None


def normalize_tag(tag: str) -> str:
    cleaned = tag.strip()
    if cleaned.startswith("refs/tags/"):
        cleaned = cleaned[len("refs/tags/"):]
    return cleaned[1:] if cleaned.startswith("v") else cleaned


def cmd_check(expected_tag: str | None) -> int:
    errors: list[str] = []

    try:
        cargo_version = read_workspace_version(CARGO_TOML)
        validate_semver(cargo_version, "Cargo.toml [workspace.package].version")
    except (OSError, ValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    errors.extend(check_member_crates(CRATES_DIR))

    try:
        pub_semver, pub_build = read_pubspec_version(PUBSPEC_YAML)
    except (OSError, ValueError) as exc:
        errors.append(str(exc))
        pub_semver, pub_build = "", None

    if pub_semver:
        if pub_semver != cargo_version:
            errors.append(
                f"app/pubspec.yaml version '{pub_semver}' does not match "
                f"Cargo.toml workspace version '{cargo_version}'"
            )
        if parse_positive_int(pub_build) is None:
            errors.append(
                f"app/pubspec.yaml build number must be a positive integer after '+' "
                f"(got {pub_build!r}; expected e.g. '{cargo_version}+1')"
            )

    if expected_tag is not None:
        tag_version = normalize_tag(expected_tag)
        if tag_version != cargo_version:
            errors.append(
                f"Git tag '{expected_tag}' (normalized '{tag_version}') does not match "
                f"Cargo.toml workspace version '{cargo_version}'"
            )

    if errors:
        for err in errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    pub_full = f"{pub_semver}+{pub_build}"
    tag_note = f", tag={expected_tag}" if expected_tag else ""
    print(f"OK: Cargo.toml={cargo_version}, app/pubspec.yaml={pub_full}{tag_note}")
    return 0


def cmd_sync(target_version: str | None, build_number: int | None, bump_build: bool) -> int:
    if build_number is not None and build_number < 1:
        print("ERROR: --build-number must be >= 1", file=sys.stderr)
        return 1
    if build_number is not None and bump_build:
        print("ERROR: --build-number and --bump-build cannot be used together", file=sys.stderr)
        return 1

    try:
        if target_version is not None:
            semver = validate_semver(target_version, "--set")
            cargo_changed = write_workspace_version(CARGO_TOML, semver)
        else:
            semver = validate_semver(
                read_workspace_version(CARGO_TOML),
                "Cargo.toml [workspace.package].version",
            )
            cargo_changed = False

        _, existing_build_raw = read_pubspec_version(PUBSPEC_YAML)
        existing_build = parse_positive_int(existing_build_raw) or 1
        if build_number is not None:
            next_build = build_number
        elif bump_build:
            next_build = existing_build + 1
        else:
            next_build = existing_build

        pub_changed = write_pubspec_version(PUBSPEC_YAML, semver, next_build)
    except (OSError, ValueError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    member_errors = check_member_crates(CRATES_DIR)
    if member_errors:
        for err in member_errors:
            print(f"ERROR: {err}", file=sys.stderr)
        return 1

    print(
        f"SYNCED: Cargo.toml={semver} ({'updated' if cargo_changed else 'unchanged'}), "
        f"app/pubspec.yaml={semver}+{next_build} ({'updated' if pub_changed else 'unchanged'})"
    )
    if cargo_changed:
        print("NOTE: Run `cargo check --workspace` (or `cargo test --workspace`) to refresh Cargo.lock.")
    return 0


def parse_args(argv: list[str]) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "Sync and verify Laxpud Colophon version across Cargo.toml "
            "(single source of truth) and app/pubspec.yaml."
        )
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument(
        "--check",
        action="store_true",
        help="verify Cargo.toml, crates/*/Cargo.toml, and app/pubspec.yaml are aligned",
    )
    mode.add_argument(
        "--print",
        dest="print_version",
        action="store_true",
        help="print the single-source workspace version from Cargo.toml",
    )
    mode.add_argument(
        "--set",
        metavar="X.Y.Z",
        help="set Cargo.toml [workspace.package].version and sync app/pubspec.yaml",
    )
    parser.add_argument(
        "--tag",
        metavar="TAG",
        help="used with --check: verify the Git tag (e.g. v0.2.0 or refs/tags/v0.2.0) matches Cargo.toml",
    )
    parser.add_argument(
        "--build-number",
        type=int,
        metavar="N",
        help="explicit positive integer build number for app/pubspec.yaml (+N)",
    )
    parser.add_argument(
        "--bump-build",
        action="store_true",
        help="increment app/pubspec.yaml build number (+N) by 1",
    )
    return parser.parse_args(argv)


def main(argv: list[str] | None = None) -> int:
    args = parse_args(sys.argv[1:] if argv is None else argv)

    if args.tag is not None and not args.check:
        print("ERROR: --tag can only be used together with --check", file=sys.stderr)
        return 2

    if args.print_version:
        try:
            version = validate_semver(
                read_workspace_version(CARGO_TOML),
                "Cargo.toml [workspace.package].version",
            )
        except (OSError, ValueError) as exc:
            print(f"ERROR: {exc}", file=sys.stderr)
            return 1
        print(version)
        return 0

    if args.check:
        return cmd_check(args.tag)

    return cmd_sync(args.set, args.build_number, args.bump_build)


if __name__ == "__main__":
    raise SystemExit(main())
