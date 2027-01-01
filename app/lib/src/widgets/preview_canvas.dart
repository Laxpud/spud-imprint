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
    this.compact = false,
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
  final bool compact;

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

    final noticeWidgets = <Widget>[
      if (warningNotices.isNotEmpty) ...[
        for (final notice in warningNotices)
          Container(
            margin: const EdgeInsets.only(bottom: 6),
            padding: EdgeInsets.symmetric(
              horizontal: widget.compact ? 8 : 10,
              vertical: widget.compact ? 5 : 7,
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
      if (infoNotices.isNotEmpty)
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 8 : 10,
            vertical: widget.compact ? 5 : 7,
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
    ];

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(widget.compact ? 10 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _MetricsHeader(
              layout: activeLayout,
              metadata: widget.preview?.metadata,
              loading: widget.loading,
              compact: widget.compact,
              onOpenFullscreen: widget.preview == null
                  ? null
                  : () => _openFullscreen(context, widget.preview!),
            ),
            if (noticeWidgets.isNotEmpty) ...[
              SizedBox(height: widget.compact ? 6 : 10),
              if (widget.compact)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 84),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: noticeWidgets,
                    ),
                  ),
                )
              else
                ...noticeWidgets,
            ],
            SizedBox(height: widget.compact ? 8 : 12),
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
        child: SingleChildScrollView(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: widget.compact ? 8 : 16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.photo_size_select_actual_outlined,
                size: widget.compact ? 36 : 48,
                color: colorScheme.onSurfaceVariant.withValues(alpha: 0.6),
              ),
              SizedBox(height: widget.compact ? 8 : 12),
              Text(
                widget.selectedPhotoPath == null
                    ? (widget.compact
                          ? '点击上方按钮添加并选择照片查看实时预览'
                          : '请先在左侧添加并选择一张照片查看实时预览')
                    : '正在生成预览缩略图...',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final inset = widget.compact ? 22.0 : 32.0;
        final availW = math.max(constraints.maxWidth - inset, 1.0);
        final availH = math.max(constraints.maxHeight - inset, 1.0);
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
                      filterQuality: FilterQuality.medium,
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
          child: CustomPaint(
            painter: _DashedRectPainter(
              color: isSelected
                  ? colorScheme.primary
                  : colorScheme.primary.withValues(alpha: 0.40),
              strokeWidth: isSelected ? 1.5 : 1.0,
              dashLength: 5.0,
              gapLength: 3.5,
              borderRadius: 3.0,
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: isSelected
                    ? colorScheme.primary.withValues(
                        alpha: isDragging ? 0.14 : 0.05,
                      )
                    : Colors.transparent,
                borderRadius: BorderRadius.circular(3),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openFullscreen(
    BuildContext context,
    PreviewResultDto preview,
  ) async {
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black87,
      useSafeArea: false,
      builder: (_) => _FullscreenPreviewDialog(preview: preview),
    );
  }
}

class _DashedRectPainter extends CustomPainter {
  const _DashedRectPainter({
    required this.color,
    required this.strokeWidth,
    required this.dashLength,
    required this.gapLength,
    required this.borderRadius,
  });

  final Color color;
  final double strokeWidth;
  final double dashLength;
  final double gapLength;
  final double borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = strokeWidth / 2;
    final rect = Rect.fromLTWH(
      inset,
      inset,
      math.max(0.0, size.width - strokeWidth),
      math.max(0.0, size.height - strokeWidth),
    );
    final rrect = RRect.fromRectAndRadius(rect, Radius.circular(borderRadius));
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth;

    for (final metric in path.computeMetrics()) {
      double distance = 0.0;
      while (distance < metric.length) {
        final next = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, next), paint);
        distance += dashLength + gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRectPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.strokeWidth != strokeWidth ||
        oldDelegate.dashLength != dashLength ||
        oldDelegate.gapLength != gapLength ||
        oldDelegate.borderRadius != borderRadius;
  }
}

class _FullscreenPreviewDialog extends StatefulWidget {
  const _FullscreenPreviewDialog({required this.preview});

  final PreviewResultDto preview;

  @override
  State<_FullscreenPreviewDialog> createState() =>
      _FullscreenPreviewDialogState();
}

class _FullscreenPreviewDialogState extends State<_FullscreenPreviewDialog> {
  final TransformationController _transformController =
      TransformationController();

  @override
  void dispose() {
    _transformController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final preview = widget.preview;
    final layout = preview.fullLayout;

    return Dialog.fullscreen(
      backgroundColor: Colors.black.withValues(alpha: 0.92),
      child: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _transformController,
              minScale: 0.5,
              maxScale: 6.0,
              boundaryMargin: const EdgeInsets.all(120),
              child: Center(
                child: Image.memory(
                  preview.pngBytes,
                  fit: BoxFit.contain,
                  filterQuality: FilterQuality.medium,
                  gaplessPlayback: true,
                ),
              ),
            ),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: 16,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.55),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '输出 ${layout.canvasWidth} × ${layout.canvasHeight} px'
                      '  ·  预览 ${preview.previewWidth} × ${preview.previewHeight} px'
                      '  ·  滚轮缩放 / 拖拽平移',
                      style: const TextStyle(color: Colors.white, fontSize: 13),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    tooltip: '重置缩放',
                    color: Colors.white,
                    onPressed: () =>
                        _transformController.value = Matrix4.identity(),
                    icon: const Icon(Icons.fit_screen_outlined),
                  ),
                  IconButton(
                    tooltip: '退出全屏',
                    color: Colors.white,
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MetricsHeader extends StatelessWidget {
  const _MetricsHeader({
    required this.layout,
    required this.metadata,
    required this.loading,
    required this.onOpenFullscreen,
    this.compact = false,
  });

  final LayoutInspectionDto? layout;
  final PhotoMetadataDto? metadata;
  final bool loading;
  final VoidCallback? onOpenFullscreen;
  final bool compact;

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
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Wrap(
                spacing: compact ? 6 : 8,
                runSpacing: compact ? 4 : 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  _ChipBadge(
                    label: '输出',
                    value: '${layout!.canvasWidth} × ${layout!.canvasHeight} px',
                    compact: compact,
                  ),
                  _ChipBadge(
                    label: '照片',
                    value:
                        '${layout!.photoRect.width} × ${layout!.photoRect.height} px',
                    compact: compact,
                  ),
                  if (layout!.targetDpi != null)
                    _ChipBadge(
                      label: '目标 DPI',
                      value: layout!.targetDpi!.toStringAsFixed(0),
                      compact: compact,
                    ),
                  if (effDpi != null)
                    _ChipBadge(
                      label: '有效 DPI',
                      value: effDpi.toStringAsFixed(1),
                      compact: compact,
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
            ),
            if (onOpenFullscreen != null)
              IconButton(
                tooltip: '全屏查看',
                visualDensity: VisualDensity.compact,
                onPressed: onOpenFullscreen,
                icon: const Icon(Icons.fullscreen),
              ),
          ],
        ),
        if (exifSummary.isNotEmpty) ...[
          SizedBox(height: compact ? 4 : 6),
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
    this.compact = false,
  });

  final String label;
  final String value;
  final Color? background;
  final Color? foreground;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final bg = background ?? colorScheme.surfaceContainerHighest;
    final fg = foreground ?? colorScheme.onSurface;

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 7 : 10,
        vertical: compact ? 3 : 5,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: RichText(
        text: TextSpan(
          style: (compact ? textTheme.labelSmall : textTheme.labelMedium)
              ?.copyWith(color: fg),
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
