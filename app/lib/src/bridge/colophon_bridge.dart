import '../rust/api/core.dart' as rust_core;

export '../rust/api/core.dart'
    show
        BatchExportRequestDto,
        BatchItemSummaryDto,
        BatchProgressDto,
        CoreInfo,
        LayoutInspectionDto,
        LayoutRectDto,
        LayoutWarningDto,
        PhotoInfoDto,
        PhotoMetadataDto,
        PresetSummary,
        PreviewElementBoxDto,
        PreviewResultDto;

/// Abstraction over the generated Rust FFI bindings so widget tests can inject a fake.
abstract class ColophonBridge {
  rust_core.CoreInfo getCoreInfo();

  List<rust_core.PresetSummary> listStylePresets();

  List<rust_core.PresetSummary> listProfilePresets();

  List<String> listSystemFonts();

  String getStylePresetJson(String id);

  String getProfilePresetJson(String id);

  Future<List<String>> listInputImages(String dirPath);

  Future<rust_core.PhotoInfoDto> readPhotoInfo(String path);

  Future<rust_core.LayoutInspectionDto> inspectLayout({
    required int sourceWidth,
    required int sourceHeight,
    required String styleIdOrJson,
    required String profileIdOrJson,
  });

  Future<rust_core.PreviewResultDto> renderPreview({
    required String imagePath,
    required String styleIdOrJson,
    required String profileIdOrJson,
    required int maxEdgePx,
    required Map<String, String> customVars,
    required List<String> logoSearchDirs,
  });

  String exportStyleToml(String styleJson);

  void saveStyleConfig({required String path, required String styleJson});

  String loadStyleConfig(String path);

  Future<rust_core.BatchItemSummaryDto> exportSinglePhoto({
    required String imagePath,
    required String outputPath,
    required String styleIdOrJson,
    required String profileIdOrJson,
    required bool overwrite,
    required Map<String, String> customVars,
    required List<String> logoSearchDirs,
  });

  Stream<rust_core.BatchProgressDto> startBatchExport(
    rust_core.BatchExportRequestDto request,
  );

  bool cancelBatchExport(String jobId);
}

/// Default bridge backed by `flutter_rust_bridge` and `colophon-core`.
class FrbColophonBridge implements ColophonBridge {
  const FrbColophonBridge();

  @override
  rust_core.CoreInfo getCoreInfo() => rust_core.getCoreInfo();

  @override
  List<rust_core.PresetSummary> listStylePresets() =>
      rust_core.listStylePresets();

  @override
  List<rust_core.PresetSummary> listProfilePresets() =>
      rust_core.listProfilePresets();

  @override
  List<String> listSystemFonts() => rust_core.listSystemFonts();

  @override
  String getStylePresetJson(String id) =>
      rust_core.getStylePresetJson(id: id);

  @override
  String getProfilePresetJson(String id) =>
      rust_core.getProfilePresetJson(id: id);

  @override
  Future<List<String>> listInputImages(String dirPath) =>
      rust_core.listInputImages(dirPath: dirPath);

  @override
  Future<rust_core.PhotoInfoDto> readPhotoInfo(String path) =>
      rust_core.readPhotoInfo(path: path);

  @override
  Future<rust_core.LayoutInspectionDto> inspectLayout({
    required int sourceWidth,
    required int sourceHeight,
    required String styleIdOrJson,
    required String profileIdOrJson,
  }) => rust_core.inspectLayout(
    sourceWidth: sourceWidth,
    sourceHeight: sourceHeight,
    styleIdOrJson: styleIdOrJson,
    profileIdOrJson: profileIdOrJson,
  );

  @override
  Future<rust_core.PreviewResultDto> renderPreview({
    required String imagePath,
    required String styleIdOrJson,
    required String profileIdOrJson,
    required int maxEdgePx,
    required Map<String, String> customVars,
    required List<String> logoSearchDirs,
  }) => rust_core.renderPreview(
    imagePath: imagePath,
    styleIdOrJson: styleIdOrJson,
    profileIdOrJson: profileIdOrJson,
    maxEdgePx: maxEdgePx,
    customVars: customVars,
    logoSearchDirs: logoSearchDirs,
  );

  @override
  String exportStyleToml(String styleJson) =>
      rust_core.exportStyleToml(styleJson: styleJson);

  @override
  void saveStyleConfig({required String path, required String styleJson}) =>
      rust_core.saveStyleConfig(path: path, styleJson: styleJson);

  @override
  String loadStyleConfig(String path) =>
      rust_core.loadStyleConfig(path: path);

  @override
  Future<rust_core.BatchItemSummaryDto> exportSinglePhoto({
    required String imagePath,
    required String outputPath,
    required String styleIdOrJson,
    required String profileIdOrJson,
    required bool overwrite,
    required Map<String, String> customVars,
    required List<String> logoSearchDirs,
  }) => rust_core.exportSinglePhoto(
    imagePath: imagePath,
    outputPath: outputPath,
    styleIdOrJson: styleIdOrJson,
    profileIdOrJson: profileIdOrJson,
    overwrite: overwrite,
    customVars: customVars,
    logoSearchDirs: logoSearchDirs,
  );

  @override
  Stream<rust_core.BatchProgressDto> startBatchExport(
    rust_core.BatchExportRequestDto request,
  ) => rust_core.startBatchExport(request: request);

  @override
  bool cancelBatchExport(String jobId) =>
      rust_core.cancelBatchExport(jobId: jobId);
}
