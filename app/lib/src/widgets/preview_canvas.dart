import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../bridge/colophon_bridge.dart';
import '../utils/warning_formatter.dart';

/// Center preview pane displaying the Rust-rendered thumbnail, DPI/warning bar, and drag overlay.
class PreviewCanvas extends StatefulWidget {
  const PreviewCanvas({
    super.key,
    required this.preview,
    required this.fallbackLayout,
    required this.error,
    required this.loading,
    required this.selectedPhotoPath,
    required this.selectedElementIndex,
    required this.onSelectElement,
    required this.onDragElementEnd,
  });

  final PreviewResultDto? preview;
  final LayoutInspectionDto? fallbackLayout;
  final String? error;
  final bool loading;
  final String? selectedPhotoPath;
  final int? selectedElementIndex;
  final ValueChanged<int?> onSelectElement;
  final void Function(int index, double dxPreviewPx, double dyPreviewPx)
  onDragElementEnd;

  @override
  State<PreviewCanvas> createState() => _PreviewCanvasState();
}

class _PreviewCanvasState extends State<PreviewCanvas> {
  int? _draggingIndex;
  Offset _dragDeltaDisplay = Offset.zero;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final activeLayout = widget.preview?.fullLayout ?? widget.fallbackLayout;
    final rawWarnings =
        widget.preview?.warnings ?? activeLayout?.warnings ?? const [];
    final notices = formatUserNotices(rawWarnings);
    final warningNotices = notices
        .where((n) => n.severity == NoticeSeverity.warning)
        .toList();
    final infoNotices = notices
        .where((n) => n.severity == NoticeSeverity.info)
        .toList();

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MetricsHeader(
              layout: activeLayout,
              metadata: widget.preview?.metadata,
              loading: widget.loading,
            ),
            if (warningNotices.isNotEmpty) ...[
              const SizedBox(height: 10),
              for (final notice in warningNotices)
                Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        size: 16,
                        color: colorScheme.onErrorContainer,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          notice.message,
                          style: textTheme.bodySmall?.copyWith(
                            color: colorScheme.onErrorContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
            if (infoNotices.isNotEmpty) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.75,
                  ),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.info_outline,
                      size: 16,
                      color: colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        infoNotices.map((n) => n.message).join(' · '),
                        style: textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 12),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.65,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: _buildViewport(context),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildViewport(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (widget.error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            '预览暂时无法生成：${widget.error}',
            style: textTheme.bodyMedium?.copyWith(color: colorScheme.error),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    final preview = widget.preview;
    if (preview == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.photo_size_select_actual_outlined,
              size: 48,
              color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
            ),
            const SizedBox(height: 12),
            Text(
              widget.selectedPhotoPath == null
                  ? '请先在左侧添加并选择一张照片查看实时预览'
                  : '正在生成预览缩略图...',
              style: textTheme.bodyMedium?.copyWith(
                color: colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = math.max(constraints.maxWidth - 32, 1.0);
        final availH = math.max(constraints.maxHeight - 32, 1.0);
        final imgRatio =
            preview.previewWidth / math.max(preview.previewHeight, 1);

        double drawW = availW;
        double drawH = drawW / imgRatio;
        if (drawH > availH) {
          drawH = availH;
          drawW = drawH * imgRatio;
        }
        final scaleX = drawW / math.max(preview.previewWidth, 1);
        final scaleY = drawH / math.max(preview.previewHeight, 1);

        return Center(
          child: SizedBox(
            width: drawW,
            height: drawH,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                GestureDetector(
                  onTap: () => widget.onSelectElement(null),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.14),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Image.memory(
                      preview.pngBytes,
                      width: drawW,
                      height: drawH,
                      fit: BoxFit.fill,
                      gaplessPlayback: true,
                    ),
                  ),
                ),
                for (final box in preview.elementBoxes)
                  _buildElementOverlay(
                    context,
                    box: box,
                    scaleX: scaleX,
                    scaleY: scaleY,
                  ),
                if (widget.loading)
                  Positioned(
                    right: 8,
                    top: 8,
                    child: Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: colorScheme.surface.withValues(alpha: 0.85),
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildElementOverlay(
    BuildContext context, {
    required PreviewElementBoxDto box,
    required double scaleX,
    required double scaleY,
  }) {
    final colorScheme = Theme.of(context).colorScheme;
    final idx = box.index;
    final isSelected = widget.selectedElementIndex == idx;
    final isDragging = _draggingIndex == idx;
    final dx = isDragging ? _dragDeltaDisplay.dx : 0.0;
    final dy = isDragging ? _dragDeltaDisplay.dy : 0.0;

    final left = box.rect.x * scaleX + dx;
    final top = box.rect.y * scaleY + dy;
    final width = math.max(box.rect.width * scaleX, 16.0);
    final height = math.max(box.rect.height * scaleY, 16.0);

    return Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: MouseRegion(
        cursor: isSelected ? SystemMouseCursors.grab : SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => widget.onSelectElement(idx),
          onPanStart: (_) {
            widget.onSelectElement(idx);
            setState(() {
              _draggingIndex = idx;
              _dragDeltaDisplay = Offset.zero;
            });
          },
          onPanUpdate: (details) {
            if (_draggingIndex != idx) return;
            setState(() {
              _dragDeltaDisplay += details.delta;
            });
          },
          onPanEnd: (_) {
            if (_draggingIndex != idx) return;
            final delta = _dragDeltaDisplay;
            setState(() {
              _draggingIndex = null;
              _dragDeltaDisplay = Offset.zero;
            });
            if (delta.dx.abs() >= 1.0 || delta.dy.abs() >= 1.0) {
              widget.onDragElementEnd(
                idx,
                delta.dx / math.max(scaleX, 0.0001),
                delta.dy / math.max(scaleY, 0.0001),
              );
            }
          },
          child: Container(
            decoration: BoxDecoration(
              border: Border.all(
                color: isSelected
                    ? colorScheme.primary
                    : colorScheme.primary.withValues(alpha: 0.25),
                width: isSelected ? 1.8 : 1.0,
              ),
              color: isSelected
                  ? colorScheme.primary.withValues(
                      alpha: isDragging ? 0.16 : 0.06,
                    )
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        ),
      ),
    );
  }
}

class _MetricsHeader extends StatelessWidget {
  const _MetricsHeader({
    required this.layout,
    required this.metadata,
    required this.loading,
  });

  final LayoutInspectionDto? layout;
  final PhotoMetadataDto? metadata;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    if (layout == null) {
      return Row(
        children: [
          Text('预览与规格检视', style: textTheme.titleSmall),
          const Spacer(),
          if (loading)
            const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
        ],
      );
    }

    final effDpi = layout!.effectiveDpi;
    final hasLowDpiWarning = layout!.warnings.any(
      (w) => w.code == 'effective_dpi_below_threshold',
    );
    final exifSummary = _formatExifSummary(metadata);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            _ChipBadge(
              label: '输出',
              value: '${layout!.canvasWidth} × ${layout!.canvasHeight} px',
            ),
            _ChipBadge(
              label: '照片',
              value:
                  '${layout!.photoRect.width} × ${layout!.photoRect.height} px',
            ),
            if (layout!.targetDpi != null)
              _ChipBadge(
                label: '目标 DPI',
                value: layout!.targetDpi!.toStringAsFixed(0),
              ),
            if (effDpi != null)
              _ChipBadge(
                label: '有效 DPI',
                value: effDpi.toStringAsFixed(1),
                background: hasLowDpiWarning
                    ? colorScheme.errorContainer
                    : colorScheme.primaryContainer,
                foreground: hasLowDpiWarning
                    ? colorScheme.onErrorContainer
                    : colorScheme.onPrimaryContainer,
              ),
            if (loading)
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
          ],
        ),
        if (exifSummary.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            exifSummary,
            style: textTheme.bodySmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );
  }

  String _formatExifSummary(PhotoMetadataDto? meta) {
    if (meta == null || !meta.hasExif) return '';
    final parts = <String>[
      if (meta.make != null || meta.model != null)
        [meta.make, meta.model].whereType<String>().join(' ').trim(),
      if (meta.focalLength35Mm != null)
        meta.focalLength35Mm!
      else if (meta.focalLength != null)
        meta.focalLength!,
      if (meta.aperture != null) meta.aperture!,
      if (meta.shutterSpeed != null) meta.shutterSpeed!,
      if (meta.iso != null) 'ISO ${meta.iso}',
      if (meta.date != null) meta.date!,
    ];
    return parts.where((p) => p.isNotEmpty).join(' · ');
  }
}

class _ChipBadge extends StatelessWidget {
  const _ChipBadge({
    required this.label,
    required this.value,
    this.background,
    this.foreground,
  });

  final String label;
  final String value;
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bg = background ?? colorScheme.surfaceContainerHighest;
    final fg = foreground ?? colorScheme.onSurface;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: RichText(
        text: TextSpan(
          style: textTheme.labelMedium?.copyWith(color: fg),
          children: [
            TextSpan(
              text: '$label ',
              style: TextStyle(color: fg.withValues(alpha: 0.72)),
            ),
            TextSpan(
              text: value,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}
