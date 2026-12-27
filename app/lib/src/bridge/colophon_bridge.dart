import '../rust/api/core.dart' as rust_core;

export '../rust/api/core.dart'
    show
        CoreInfo,
        LayoutInspectionDto,
        LayoutRectDto,
        LayoutWarningDto,
        PresetSummary;

/// Abstraction over the generated Rust FFI bindings so widget tests can inject a fake.
abstract class ColophonBridge {
  rust_core.CoreInfo getCoreInfo();

  List<rust_core.PresetSummary> listStylePresets();

  List<rust_core.PresetSummary> listProfilePresets();

  String getStylePresetJson(String id);

  String getProfilePresetJson(String id);

  Future<rust_core.LayoutInspectionDto> inspectLayout({
    required int sourceWidth,
    required int sourceHeight,
    required String styleIdOrJson,
    required String profileIdOrJson,
  });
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
  String getStylePresetJson(String id) =>
      rust_core.getStylePresetJson(id: id);

  @override
  String getProfilePresetJson(String id) =>
      rust_core.getProfilePresetJson(id: id);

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
}
