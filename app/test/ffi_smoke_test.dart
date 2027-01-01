import 'dart:io';

import 'package:colophon_app/src/rust/api/core.dart';
import 'package:colophon_app/src/rust/frb_generated.dart';
import 'package:flutter_rust_bridge/flutter_rust_bridge_for_generated.dart';
import 'package:flutter_test/flutter_test.dart';

String _defaultFfiLibraryPath() {
  if (Platform.isWindows) return '../target/debug/colophon_ffi.dll';
  if (Platform.isMacOS) return '../target/debug/libcolophon_ffi.dylib';
  return '../target/debug/libcolophon_ffi.so';
}

void main() {
  final dllPath =
      Platform.environment['COLOPHON_FFI_LIB'] ??
      Platform.environment['COLOPHON_FFI_DLL'] ??
      _defaultFfiLibraryPath();
  final dllFile = File(dllPath);
  final fixtureFile = File('../tests/fixtures/sample_exif.jpg');

  setUpAll(() async {
    if (!dllFile.existsSync()) return;
    await RustLib.init(
      externalLibrary: ExternalLibrary.open(dllFile.absolute.path),
    );
  });

  tearDownAll(() {
    if (!dllFile.existsSync()) return;
    RustLib.dispose();
  });

  test(
    'Live Rust FFI bridge returns core info, presets, and low-DPI warning',
    () async {
      final info = getCoreInfo();
      expect(info.schemaVersion, 2);
      expect(info.supportedExtensions, contains('jpg'));

      final fonts = listSystemFonts();
      expect(fonts, isNotEmpty);

      final styles = listStylePresets();
      final profiles = listProfilePresets();
      expect(styles.length, 4);
      expect(profiles.length, 5);
      expect(styles.any((s) => s.id == 'postcard-date-overlay'), isTrue);
      expect(
        profiles.any((p) => p.id == 'print-canon-kp108in-300dpi'),
        isTrue,
      );

      final upscaleProfileJson = getProfilePresetJson(
        id: 'print-4x6-300dpi',
      ).replaceFirst('"allow_upscale": false', '"allow_upscale": true');
      final layout = await inspectLayout(
        sourceWidth: 900,
        sourceHeight: 600,
        styleIdOrJson: 'gallery-bottom-bar',
        profileIdOrJson: upscaleProfileJson,
      );
      expect(layout.canvasWidth, 1800);
      expect(layout.canvasHeight, 1200);
      expect(layout.targetDpi, 300.0);
      expect(
        layout.warnings.any((w) => w.code == 'effective_dpi_below_threshold'),
        isTrue,
      );
    },
    skip: dllFile.existsSync()
        ? false
        : 'colophon_ffi.dll not found at ${dllFile.path}',
  );

  test(
    'Live Rust FFI renders preview PNG, round-trips style TOML, and streams batch export',
    () async {
      final fixturePath = fixtureFile.absolute.path;
      final photoInfo = await readPhotoInfo(path: fixturePath);
      expect(photoInfo.width, greaterThan(0));
      expect(photoInfo.metadata.hasExif, isTrue);

      final preview = await renderPreview(
        imagePath: fixturePath,
        styleIdOrJson: 'gallery-bottom-bar',
        profileIdOrJson: 'print-4x6-300dpi',
        maxEdgePx: 600,
        customVars: const {'title': 'Smoke'},
        logoSearchDirs: const [],
      );
      expect(preview.pngBytes.length, greaterThan(100));
      expect(preview.pngBytes.sublist(0, 4), [0x89, 0x50, 0x4E, 0x47]);
      expect(preview.fullLayout.canvasWidth, 1800);
      expect(preview.elementBoxes, isNotEmpty);

      final tempDir = Directory.systemTemp.createTempSync('colophon_ffi_smoke_');
      try {
        final stylePath = '${tempDir.path}${Platform.pathSeparator}style.toml';
        final styleJson = getStylePresetJson(id: 'gallery-bottom-bar');
        final toml = exportStyleToml(styleJson: styleJson);
        expect(toml, contains('schema_version = 2'));
        saveStyleConfig(path: stylePath, styleJson: styleJson);
        final reloaded = loadStyleConfig(path: stylePath);
        expect(reloaded, contains('gallery-bottom-bar'));

        final events = await startBatchExport(
          request: BatchExportRequestDto(
            jobId: 'smoke-job-1',
            inputPaths: [fixturePath],
            outputDir: tempDir.path,
            styleIdOrJson: 'minimal-white',
            profileIdsOrJson: const ['social-2048-srgb'],
            filenameTemplate: '{stem}_{profile}',
            overwrite: true,
            customVars: const {},
            logoSearchDirs: const [],
          ),
        ).toList();

        expect(events, isNotEmpty);
        final last = events.last;
        expect(last.done, isTrue);
        expect(last.succeeded, 1);
        expect(last.failed, 0);
        expect(last.cancelled, isFalse);

        final exported = File(
          '${tempDir.path}${Platform.pathSeparator}sample_exif_social-2048-srgb.jpeg',
        );
        expect(exported.existsSync(), isTrue);

        final singleOut =
            '${tempDir.path}${Platform.pathSeparator}single_smoke.jpeg';
        final singleResult = await exportSinglePhoto(
          imagePath: fixturePath,
          outputPath: singleOut,
          styleIdOrJson: 'minimal-white',
          profileIdOrJson: 'social-2048-srgb',
          overwrite: true,
          customVars: const {},
          logoSearchDirs: const [],
        );
        expect(singleResult.ok, isTrue);
        expect(File(singleResult.output).existsSync(), isTrue);
      } finally {
        tempDir.deleteSync(recursive: true);
      }
    },
    skip: dllFile.existsSync() && fixtureFile.existsSync()
        ? false
        : 'colophon_ffi.dll or sample_exif.jpg missing',
  );
}
