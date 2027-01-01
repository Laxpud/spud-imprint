import 'package:file_selector/file_selector.dart';

export 'media_storage_service.dart';

/// Abstraction over native OS file/directory dialogs so widget tests can inject fakes.
abstract class FilePickerService {
  Future<List<String>> pickImages();

  Future<String?> pickDirectory({String? confirmButtonText});

  Future<String?> pickSvgFile();

  Future<String?> pickFontFile();

  Future<String?> pickOpenStyleConfig();

  Future<String?> pickSaveStyleConfig({String? suggestedName});

  Future<String?> pickSaveExportImage({
    required String suggestedName,
    required String extension,
  });
}

/// Default implementation backed by `file_selector`.
class FlutterFilePickerService implements FilePickerService {
  const FlutterFilePickerService();

  static const _imageGroup = XTypeGroup(
    label: '图片文件',
    extensions: ['jpg', 'jpeg', 'png', 'bmp', 'tiff', 'tif'],
  );

  static const _svgGroup = XTypeGroup(
    label: 'SVG Logo',
    extensions: ['svg'],
  );

  static const _fontGroup = XTypeGroup(
    label: '字体文件',
    extensions: ['ttf', 'otf', 'ttc'],
  );

  static const _styleConfigGroup = XTypeGroup(
    label: '样式配置文件',
    extensions: ['toml', 'json'],
  );

  @override
  Future<List<String>> pickImages() async {
    final files = await openFiles(acceptedTypeGroups: const [_imageGroup]);
    return files.map((file) => file.path).toList();
  }

  @override
  Future<String?> pickDirectory({String? confirmButtonText}) {
    return getDirectoryPath(confirmButtonText: confirmButtonText);
  }

  @override
  Future<String?> pickSvgFile() async {
    final file = await openFile(acceptedTypeGroups: const [_svgGroup]);
    return file?.path;
  }

  @override
  Future<String?> pickFontFile() async {
    final file = await openFile(acceptedTypeGroups: const [_fontGroup]);
    return file?.path;
  }

  @override
  Future<String?> pickOpenStyleConfig() async {
    final file = await openFile(acceptedTypeGroups: const [_styleConfigGroup]);
    return file?.path;
  }

  @override
  Future<String?> pickSaveStyleConfig({String? suggestedName}) async {
    final location = await getSaveLocation(
      acceptedTypeGroups: const [_styleConfigGroup],
      suggestedName: suggestedName ?? 'custom-style.toml',
    );
    return location?.path;
  }

  @override
  Future<String?> pickSaveExportImage({
    required String suggestedName,
    required String extension,
  }) async {
    final normalizedExt = extension.replaceFirst('.', '').toLowerCase();
    final location = await getSaveLocation(
      acceptedTypeGroups: [
        XTypeGroup(
          label: normalizedExt.toUpperCase(),
          extensions: [normalizedExt],
        ),
      ],
      suggestedName: suggestedName,
    );
    return location?.path;
  }
}
