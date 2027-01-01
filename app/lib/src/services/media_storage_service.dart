import 'file_picker_service.dart';

/// Platform capabilities describing which filesystem/media operations are supported.
///
/// Desktop platforms (Windows/macOS/Linux) expose full filesystem pickers, while
/// mobile platforms (iOS/Android/HarmonyOS) typically pick from a media library
/// and save exports directly to the system photo gallery.
class StorageCapabilities {
  const StorageCapabilities({
    required this.supportsDirectoryImport,
    required this.supportsCustomOutputDirectory,
    required this.supportsLocalAssetFiles,
    required this.supportsStyleConfigFiles,
    required this.savesExportToGallery,
  });

  /// Full desktop filesystem capabilities (Windows / macOS / Linux).
  const StorageCapabilities.desktop()
    : supportsDirectoryImport = true,
      supportsCustomOutputDirectory = true,
      supportsLocalAssetFiles = true,
      supportsStyleConfigFiles = true,
      savesExportToGallery = false;

  /// Mobile gallery-oriented capabilities (iOS / Android / HarmonyOS).
  const StorageCapabilities.mobileGallery()
    : supportsDirectoryImport = false,
      supportsCustomOutputDirectory = false,
      supportsLocalAssetFiles = false,
      supportsStyleConfigFiles = true,
      savesExportToGallery = true;

  /// Whether importing a folder of photos or selecting a Logo directory is supported.
  final bool supportsDirectoryImport;

  /// Whether the user can pick an arbitrary output folder for batch export.
  final bool supportsCustomOutputDirectory;

  /// Whether arbitrary local asset files (SVG logos, TTF/OTF fonts) can be browsed.
  final bool supportsLocalAssetFiles;

  /// Whether TOML/JSON style configuration files can be imported and saved.
  final bool supportsStyleConfigFiles;

  /// Whether exported images are committed to the OS photo album/gallery.
  final bool savesExportToGallery;
}

/// Resolved destination for a single-photo export operation.
class ExportSaveTarget {
  const ExportSaveTarget({
    required this.outputPath,
    this.saveToGallery = false,
    this.displayLabel,
  });

  /// Filesystem path that `colophon-core` writes the rendered image to.
  ///
  /// For mobile gallery adapters, this can be a temporary staging path that
  /// [MediaStorageService.finalizeExportedImage] moves into the system gallery.
  final String outputPath;

  /// Whether [MediaStorageService.finalizeExportedImage] commits to a gallery.
  final bool saveToGallery;

  /// Optional human-readable destination label (e.g. `'系统相册'`).
  final String? displayLabel;
}

/// Platform-agnostic media and file storage abstraction for [WorkbenchPage].
///
/// Desktop hosts default to [DesktopMediaStorageService] backed by `file_selector`.
/// Mobile hosts (iOS/Android/HarmonyOS) can inject a gallery-backed implementation
/// without modifying workbench state management.
abstract class MediaStorageService {
  StorageCapabilities get capabilities;

  Future<List<String>> pickImages();

  Future<String?> pickDirectory({String? confirmButtonText});

  Future<String?> pickSvgFile();

  Future<String?> pickFontFile();

  Future<String?> pickOpenStyleConfig();

  Future<String?> pickSaveStyleConfig({String? suggestedName});

  Future<ExportSaveTarget?> resolveSingleExportTarget({
    required String suggestedName,
    required String extension,
  });

  /// Called after `colophon-core` finishes writing a single exported image.
  Future<void> finalizeExportedImage(ExportSaveTarget target);

  /// Resolves the filesystem directory where `colophon-core` writes batch outputs.
  ///
  /// Desktop adapters simply return [selectedOutputDir]; mobile adapters can return
  /// a staging directory and commit images in [finalizeBatchExport].
  Future<String?> resolveBatchOutputDirectory({String? selectedOutputDir});

  /// Called after a batch export job completes with the successfully written paths.
  Future<void> finalizeBatchExport(List<String> outputPaths);
}

/// Adapts a legacy/desktop [FilePickerService] to [MediaStorageService].
class FilePickerMediaStorageAdapter implements MediaStorageService {
  const FilePickerMediaStorageAdapter(
    this.filePicker, {
    this.capabilities = const StorageCapabilities.desktop(),
  });

  final FilePickerService filePicker;

  @override
  final StorageCapabilities capabilities;

  @override
  Future<List<String>> pickImages() => filePicker.pickImages();

  @override
  Future<String?> pickDirectory({String? confirmButtonText}) {
    if (!capabilities.supportsDirectoryImport &&
        !capabilities.supportsCustomOutputDirectory) {
      return Future<String?>.value(null);
    }
    return filePicker.pickDirectory(confirmButtonText: confirmButtonText);
  }

  @override
  Future<String?> pickSvgFile() {
    if (!capabilities.supportsLocalAssetFiles) {
      return Future<String?>.value(null);
    }
    return filePicker.pickSvgFile();
  }

  @override
  Future<String?> pickFontFile() {
    if (!capabilities.supportsLocalAssetFiles) {
      return Future<String?>.value(null);
    }
    return filePicker.pickFontFile();
  }

  @override
  Future<String?> pickOpenStyleConfig() {
    if (!capabilities.supportsStyleConfigFiles) {
      return Future<String?>.value(null);
    }
    return filePicker.pickOpenStyleConfig();
  }

  @override
  Future<String?> pickSaveStyleConfig({String? suggestedName}) {
    if (!capabilities.supportsStyleConfigFiles) {
      return Future<String?>.value(null);
    }
    return filePicker.pickSaveStyleConfig(suggestedName: suggestedName);
  }

  @override
  Future<ExportSaveTarget?> resolveSingleExportTarget({
    required String suggestedName,
    required String extension,
  }) async {
    final path = await filePicker.pickSaveExportImage(
      suggestedName: suggestedName,
      extension: extension,
    );
    if (path == null) return null;
    return ExportSaveTarget(outputPath: path);
  }

  @override
  Future<void> finalizeExportedImage(ExportSaveTarget target) async {}

  @override
  Future<String?> resolveBatchOutputDirectory({
    String? selectedOutputDir,
  }) async {
    return selectedOutputDir;
  }

  @override
  Future<void> finalizeBatchExport(List<String> outputPaths) async {}
}

/// Default desktop storage implementation backed by `file_selector`.
class DesktopMediaStorageService extends FilePickerMediaStorageAdapter {
  const DesktopMediaStorageService({
    FilePickerService filePicker = const FlutterFilePickerService(),
  }) : super(filePicker, capabilities: const StorageCapabilities.desktop());
}
