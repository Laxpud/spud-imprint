import 'dart:io';

import 'package:material_ui/material_ui.dart';

/// Left sidebar or compact drawer managing imported input photos and active selection.
class PhotoListSidebar extends StatelessWidget {
  const PhotoListSidebar({
    super.key,
    required this.photos,
    required this.selectedPath,
    required this.onAddImages,
    required this.onAddDirectory,
    required this.onClear,
    required this.onSelectPhoto,
    this.supportsDirectoryImport = true,
    this.showCardChrome = true,
    this.onCloseDrawer,
  });

  final List<String> photos;
  final String? selectedPath;
  final VoidCallback onAddImages;
  final VoidCallback onAddDirectory;
  final VoidCallback onClear;
  final ValueChanged<String> onSelectPhoto;
  final bool supportsDirectoryImport;
  final bool showCardChrome;
  final VoidCallback? onCloseDrawer;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Text('照片队列', style: textTheme.titleSmall),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 2,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.secondaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  '${photos.length}',
                  style: textTheme.labelSmall?.copyWith(
                    color: colorScheme.onSecondaryContainer,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                tooltip: '清空列表',
                iconSize: 18,
                onPressed: photos.isEmpty ? null : onClear,
                icon: const Icon(Icons.delete_outline),
              ),
              if (onCloseDrawer != null)
                IconButton(
                  tooltip: '关闭队列',
                  iconSize: 18,
                  onPressed: onCloseDrawer,
                  icon: const Icon(Icons.close),
                ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: onAddImages,
                icon: const Icon(Icons.add_photo_alternate_outlined, size: 18),
                label: const Text('添加照片'),
              ),
              if (supportsDirectoryImport)
                OutlinedButton.icon(
                  onPressed: onAddDirectory,
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('添加目录'),
                ),
            ],
          ),
        ),
        const Divider(height: 16),
        Expanded(
          child: photos.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      supportsDirectoryImport
                          ? '点击上方按钮导入照片或目录\n支持 JPG / PNG / TIFF / BMP'
                          : '点击上方按钮导入照片\n支持 JPG / PNG / TIFF / BMP',
                      textAlign: TextAlign.center,
                      style: textTheme.bodySmall?.copyWith(
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  itemCount: photos.length,
                  itemBuilder: (context, index) {
                    final path = photos[index];
                    final name = path.split(RegExp(r'[\\/]')).last;
                    final selected = path == selectedPath;
                    final parent = File(path).parent.path
                        .split(RegExp(r'[\\/]'))
                        .last;
                    return ListTile(
                      dense: true,
                      selected: selected,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      leading: Icon(
                        Icons.image_outlined,
                        size: 18,
                        color: selected
                            ? colorScheme.primary
                            : colorScheme.onSurfaceVariant,
                      ),
                      title: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        parent,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: textTheme.labelSmall,
                      ),
                      onTap: () => onSelectPhoto(path),
                    );
                  },
                ),
        ),
      ],
    );

    if (!showCardChrome) {
      return content;
    }

    return Card(
      margin: EdgeInsets.zero,
      child: content,
    );
  }
}
