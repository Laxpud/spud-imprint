import 'package:file_selector/file_selector.dart';

/// Abstraction over native OS file/directory dialogs so widget tests can inject fakes.
abstract class FilePickerService {
  Future<List<String>> pickImages();

  Future<String?> pickDirectory({String? confirmButtonText});

  Future<String?> pickSvgFile();

  Future<String?> pickOpenStyleConfig();

  Future<String?> pickSaveStyleConfig({String? suggestedName});
}

/// Default implementation backed by `file_selector`.
class FlutterFilePickerService implements FilePickerService {
  const FlutterFilePickerService();

  static const _imageGroup = XTypeGroup(
    label: 'Images',
    extensions: ['jpg', 'jpeg', 'png', 'bmp', 'tiff', 'tif'],
  );

  static const _svgGroup = XTypeGroup(
    label: 'SVG Logos',
    extensions: ['svg'],
  );

  static const _styleConfigGroup = XTypeGroup(
    label: 'Colophon v2 Config',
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
}
