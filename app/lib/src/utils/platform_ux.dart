import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Breakpoint separating the 3-column desktop workbench from the compact/portrait layout.
const double kWideLayoutBreakpoint = 960.0;

/// Width threshold at which the compact AppBar expands the export action to show a label.
const double kCompactAppBarExportLabelBreakpoint = 560.0;

/// Platform-tuned UI and monospace typography configuration.
class PlatformTypography {
  const PlatformTypography({
    required this.fontFamily,
    required this.fontFamilyFallback,
    required this.monospaceFontFamily,
    required this.monospaceFontFamilyFallback,
  });

  final String fontFamily;
  final List<String> fontFamilyFallback;
  final String monospaceFontFamily;
  final List<String> monospaceFontFamilyFallback;
}

/// Resolves default UI font family and fallback lists for each target OS.
PlatformTypography resolvePlatformTypography(TargetPlatform platform) {
  return switch (platform) {
    TargetPlatform.macOS => const PlatformTypography(
      fontFamily: 'PingFang SC',
      fontFamilyFallback: [
        '.SF NS Text',
        'Hiragino Sans GB',
        'Helvetica Neue',
        'Noto Sans CJK SC',
        'sans-serif',
      ],
      monospaceFontFamily: 'SF Mono',
      monospaceFontFamilyFallback: ['Menlo', 'Monaco', 'monospace'],
    ),
    TargetPlatform.iOS => const PlatformTypography(
      fontFamily: 'PingFang SC',
      fontFamilyFallback: [
        '.SF UI Text',
        'Hiragino Sans GB',
        'Helvetica Neue',
        'sans-serif',
      ],
      monospaceFontFamily: 'Menlo',
      monospaceFontFamilyFallback: ['Courier New', 'monospace'],
    ),
    TargetPlatform.linux => const PlatformTypography(
      fontFamily: 'Noto Sans CJK SC',
      fontFamilyFallback: [
        'Noto Sans',
        'WenQuanYi Micro Hei',
        'Source Han Sans CN',
        'DejaVu Sans',
        'sans-serif',
      ],
      monospaceFontFamily: 'DejaVu Sans Mono',
      monospaceFontFamilyFallback: [
        'Ubuntu Mono',
        'Noto Sans Mono',
        'monospace',
      ],
    ),
    TargetPlatform.windows => const PlatformTypography(
      fontFamily: 'Microsoft YaHei UI',
      fontFamilyFallback: [
        'Microsoft YaHei',
        'Segoe UI',
        'PingFang SC',
        'Noto Sans SC',
      ],
      monospaceFontFamily: 'Consolas',
      monospaceFontFamilyFallback: ['Cascadia Mono', 'Courier New', 'monospace'],
    ),
    TargetPlatform.android || TargetPlatform.fuchsia => const PlatformTypography(
      fontFamily: 'Noto Sans SC',
      fontFamilyFallback: ['Noto Sans CJK SC', 'Roboto', 'sans-serif'],
      monospaceFontFamily: 'Roboto Mono',
      monospaceFontFamilyFallback: ['monospace'],
    ),
  };
}

/// Builds the Material 3 theme configured with platform-appropriate fonts.
ThemeData buildColophonTheme({TargetPlatform? platform}) {
  final resolvedPlatform = platform ?? defaultTargetPlatform;
  final typography = resolvePlatformTypography(resolvedPlatform);

  return ThemeData(
    useMaterial3: true,
    platform: resolvedPlatform,
    fontFamily: typography.fontFamily,
    fontFamilyFallback: typography.fontFamilyFallback,
    colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2B5B84)),
  );
}

/// Returns true on Apple platforms that use Command (`Meta`) as primary shortcut modifier.
bool usesMetaShortcutModifier(TargetPlatform platform) {
  return platform == TargetPlatform.macOS || platform == TargetPlatform.iOS;
}

/// Returns localized undo tooltip including the platform shortcut hint.
String undoTooltipForPlatform(TargetPlatform platform) {
  return usesMetaShortcutModifier(platform) ? '撤销 (⌘Z)' : '撤销 (Ctrl+Z)';
}

/// Returns localized redo tooltip including the platform shortcut hint.
String redoTooltipForPlatform(TargetPlatform platform) {
  return usesMetaShortcutModifier(platform) ? '重做 (⇧⌘Z)' : '重做 (Ctrl+Y)';
}

/// Builds platform-aware Undo / Redo keyboard shortcut bindings.
Map<ShortcutActivator, VoidCallback> buildWorkbenchShortcuts({
  required TargetPlatform platform,
  required VoidCallback onUndo,
  required VoidCallback onRedo,
}) {
  if (usesMetaShortcutModifier(platform)) {
    return {
      const SingleActivator(LogicalKeyboardKey.keyZ, meta: true): onUndo,
      const SingleActivator(
        LogicalKeyboardKey.keyZ,
        meta: true,
        shift: true,
      ): onRedo,
      const SingleActivator(LogicalKeyboardKey.keyY, meta: true): onRedo,
    };
  }
  return {
    const SingleActivator(LogicalKeyboardKey.keyZ, control: true): onUndo,
    const SingleActivator(LogicalKeyboardKey.keyY, control: true): onRedo,
    const SingleActivator(
      LogicalKeyboardKey.keyZ,
      control: true,
      shift: true,
    ): onRedo,
  };
}
