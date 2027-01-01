import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Segment descriptor for [InspectorSegmentedControl].
class InspectorSegment<T> {
  const InspectorSegment({
    required this.value,
    this.label,
    this.icon,
    this.tooltip,
    this.flex,
  }) : assert(
         label != null || icon != null,
         'InspectorSegment requires at least a label or an icon.',
       );

  final T value;
  final String? label;
  final IconData? icon;
  final String? tooltip;
  final int? flex;
}

/// Unified segmented toggle used across the inspector panel so every option bar
/// shares identical border color, corner radius, height, selection fill, and
/// crisp 12px typography.
class InspectorSegmentedControl<T> extends StatelessWidget {
  const InspectorSegmentedControl({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.height = 36,
    this.expand = true,
    this.segmentWidth = 36,
  });

  final List<InspectorSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double height;
  final bool expand;
  final double segmentWidth;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Container(
      height: height,
      decoration: BoxDecoration(
        color: colorScheme.surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: colorScheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
        children: [
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0)
              VerticalDivider(
                width: 1,
                thickness: 1,
                color: colorScheme.outlineVariant,
              ),
            _buildSegment(context, segments[i], colorScheme),
          ],
        ],
      ),
    );
  }

  Widget _buildSegment(
    BuildContext context,
    InspectorSegment<T> segment,
    ColorScheme colorScheme,
  ) {
    final selected = segment.value == value;
    final foreground = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurface;
    final iconColor = selected
        ? colorScheme.onSecondaryContainer
        : colorScheme.onSurfaceVariant;

    Widget content = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (segment.icon != null)
          Icon(
            segment.icon,
            size: segment.label == null ? 16 : 14,
            color: iconColor,
          ),
        if (segment.icon != null && segment.label != null)
          const SizedBox(width: 4),
        if (segment.label != null)
          Flexible(
            child: Text(
              segment.label!,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.15,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                color: foreground,
              ),
            ),
          ),
      ],
    );

    Widget tile = Semantics(
      button: true,
      selected: selected,
      label: segment.tooltip ?? segment.label,
      child: Material(
        color: selected ? colorScheme.secondaryContainer : Colors.transparent,
        child: InkWell(
          onTap: () => onChanged(segment.value),
          child: Container(
            height: height,
            width: expand ? null : segmentWidth,
            alignment: Alignment.center,
            padding: EdgeInsets.symmetric(
              horizontal: segment.label == null ? 0 : 6,
            ),
            child: content,
          ),
        ),
      ),
    );

    if (segment.tooltip != null) {
      tile = Tooltip(message: segment.tooltip!, child: tile);
    }

    if (expand) {
      return Expanded(flex: segment.flex ?? 1, child: tile);
    }
    return tile;
  }
}

/// Compact toggle button matching [InspectorSegmentedControl] visual tokens
/// for contextual shortcut pills (e.g. anchor shortcuts).
class InspectorChoiceButton extends StatelessWidget {
  const InspectorChoiceButton({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.height = 30,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Semantics(
      button: true,
      selected: selected,
      label: label,
      child: Material(
        color: selected ? colorScheme.secondaryContainer : colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: selected
                ? colorScheme.primary.withValues(alpha: 0.35)
                : colorScheme.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Center(
                widthFactor: 1.0,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.15,
                    fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                    color: selected
                        ? colorScheme.onSecondaryContainer
                        : colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Precision slider with:
/// - Click-to-activate focus state that enables vertical/horizontal mouse-wheel
///   fine adjustment without scrolling ancestor scroll views (and leaves outer
///   scrolling untouched when inactive).
/// - Click-to-edit top-right numeric value badge supporting Enter/blur commit,
///   Escape cancel, clamping to `[min, max]`, and invalid-input rollback.
/// - Double-tap on the label to reset to preset default when [onReset] is set.
class PrecisionSlider extends StatefulWidget {
  const PrecisionSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.valueLabel,
    required this.onChanged,
    this.unit = 'ratio',
    this.step,
    this.onChangeStart,
    this.onCommitted,
    this.onReset,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final String unit;
  final double? step;
  final VoidCallback? onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onCommitted;
  final VoidCallback? onReset;

  /// Parses user-entered numeric text (with or without `%` or unit suffix) into
  /// the underlying model value.
  static double? parseNumericInput(String raw, {required String unit}) {
    var text = raw.trim();
    if (text.isEmpty) return null;
    text = text
        .replaceAll('%', '')
        .replaceAll('％', '')
        .replaceAll(RegExp(r'(px|mm|pt)$', caseSensitive: false), '')
        .trim();
    final parsed = double.tryParse(text);
    if (parsed == null || !parsed.isFinite) return null;
    if (unit == 'ratio') {
      return parsed / 100.0;
    }
    return parsed;
  }

  @override
  State<PrecisionSlider> createState() => _PrecisionSliderState();
}

class _PrecisionSliderState extends State<PrecisionSlider> {
  late final FocusNode _sliderFocusNode;
  late final FocusNode _editFocusNode;
  final TextEditingController _editController = TextEditingController();

  bool _isActive = false;
  bool _isEditing = false;
  bool _valueHovered = false;
  bool _wheelTransactionStarted = false;
  bool _cancelEditRequested = false;

  double get _effectiveStep {
    if (widget.step != null) return widget.step!;
    if (widget.unit == 'ratio') return 0.001;
    if (widget.unit == 'px') return 1.0;
    return 0.5;
  }

  @override
  void initState() {
    super.initState();
    _sliderFocusNode = FocusNode(
      debugLabel: 'PrecisionSlider(${widget.label})',
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          node.unfocus();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    )..addListener(_onSliderFocusChanged);

    _editFocusNode = FocusNode(
      debugLabel: 'PrecisionSliderEdit(${widget.label})',
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent &&
            event.logicalKey == LogicalKeyboardKey.escape) {
          _cancelEdit();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
    )..addListener(_onEditFocusChanged);
  }

  @override
  void dispose() {
    _sliderFocusNode
      ..removeListener(_onSliderFocusChanged)
      ..dispose();
    _editFocusNode
      ..removeListener(_onEditFocusChanged)
      ..dispose();
    _editController.dispose();
    super.dispose();
  }

  void _onSliderFocusChanged() {
    if (!mounted) return;
    final focused = _sliderFocusNode.hasFocus;
    if (focused != _isActive) {
      setState(() {
        _isActive = focused;
        if (!focused) {
          _wheelTransactionStarted = false;
        }
      });
    }
  }

  void _onEditFocusChanged() {
    if (!mounted) return;
    if (!_editFocusNode.hasFocus && _isEditing) {
      if (_cancelEditRequested) {
        _cancelEditRequested = false;
        setState(() => _isEditing = false);
      } else {
        _commitEdit();
      }
    }
  }

  void _activateSlider() {
    if (_isEditing) {
      _commitEdit();
    }
    if (!_sliderFocusNode.hasFocus) {
      _sliderFocusNode.requestFocus();
    }
  }

  void _handlePointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (!_isActive || _isEditing) return;

    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (PointerSignalEvent resolvedEvent) {
        if (!mounted || !_isActive || _isEditing) return;
        final scroll = resolvedEvent as PointerScrollEvent;
        _applyWheelDelta(scroll.scrollDelta);
      },
    );
  }

  void _applyWheelDelta(Offset scrollDelta) {
    final double direction;
    if (scrollDelta.dx.abs() > scrollDelta.dy.abs()) {
      direction = scrollDelta.dx > 0 ? 1.0 : -1.0;
    } else if (scrollDelta.dy != 0) {
      direction = scrollDelta.dy < 0 ? 1.0 : -1.0;
    } else {
      return;
    }

    final raw = widget.value + direction * _effectiveStep;
    final cleaned = (raw * 1000000).round() / 1000000;
    final clamped = cleaned.clamp(widget.min, widget.max).toDouble();
    if ((clamped - widget.value).abs() < 1e-9) return;

    if (!_wheelTransactionStarted) {
      _wheelTransactionStarted = true;
      widget.onChangeStart?.call();
    }
    widget.onChanged(clamped);
  }

  String _editableTextForValue() {
    if (widget.unit == 'ratio') {
      return (widget.value * 100).toStringAsFixed(1);
    }
    return widget.value.toStringAsFixed(widget.unit == 'px' ? 0 : 1);
  }

  void _startEditing() {
    if (_isEditing) return;
    final initialText = _editableTextForValue();
    _editController.value = TextEditingValue(
      text: initialText,
      selection: TextSelection(baseOffset: 0, extentOffset: initialText.length),
    );
    _cancelEditRequested = false;
    setState(() {
      _isEditing = true;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _isEditing) {
        _editFocusNode.requestFocus();
      }
    });
  }

  void _commitEdit() {
    if (!_isEditing) return;
    final raw = _editController.text;
    setState(() {
      _isEditing = false;
    });
    if (_editFocusNode.hasFocus) {
      _editFocusNode.unfocus();
    }

    final parsed = PrecisionSlider.parseNumericInput(raw, unit: widget.unit);
    if (parsed == null) return;
    final cleaned = (parsed * 1000000).round() / 1000000;
    final clamped = cleaned.clamp(widget.min, widget.max).toDouble();
    if ((clamped - widget.value).abs() < 1e-9) return;

    widget.onChangeStart?.call();
    (widget.onCommitted ?? widget.onChanged)(clamped);
  }

  void _cancelEdit() {
    if (!_isEditing) return;
    _cancelEditRequested = true;
    setState(() {
      _isEditing = false;
    });
    if (_editFocusNode.hasFocus) {
      _editFocusNode.unfocus();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

    return TapRegion(
      onTapOutside: (_) {
        if (_isEditing) {
          _commitEdit();
        }
        if (_sliderFocusNode.hasFocus) {
          _sliderFocusNode.unfocus();
        }
      },
      child: Listener(
        onPointerSignal: _handlePointerSignal,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 120),
          margin: const EdgeInsets.symmetric(vertical: 2),
          padding: const EdgeInsets.fromLTRB(6, 4, 6, 0),
          decoration: BoxDecoration(
            color: _isActive
                ? colorScheme.primaryContainer.withValues(alpha: 0.22)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: _isActive
                  ? colorScheme.primary.withValues(alpha: 0.55)
                  : Colors.transparent,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 24,
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: widget.onReset != null
                            ? '点击激活滚轮微调 · 双击恢复默认值'
                            : '点击激活滚轮微调',
                        waitDuration: const Duration(milliseconds: 600),
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (_) => _activateSlider(),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onDoubleTap: widget.onReset,
                            child: Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    widget.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: textTheme.bodySmall?.copyWith(
                                      color: _isActive
                                          ? colorScheme.primary
                                          : colorScheme.onSurface,
                                      fontWeight: _isActive
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                    ),
                                  ),
                                ),
                                if (_isActive) ...[
                                  const SizedBox(width: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    ),
                                    decoration: BoxDecoration(
                                      color: colorScheme.primary.withValues(
                                        alpha: 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      '滚轮微调',
                                      style: textTheme.labelSmall?.copyWith(
                                        fontSize: 10,
                                        height: 1.15,
                                        color: colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildValueControl(context, colorScheme, textTheme),
                  ],
                ),
              ),
              Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: (_) => _activateSlider(),
                child: SliderTheme(
                  data: SliderTheme.of(context).copyWith(
                    overlayShape: const RoundSliderOverlayShape(
                      overlayRadius: 14,
                    ),
                    trackHeight: 3,
                  ),
                  child: SizedBox(
                    height: 32,
                    child: Slider(
                      focusNode: _sliderFocusNode,
                      value: widget.value.clamp(widget.min, widget.max),
                      min: widget.min,
                      max: widget.max,
                      onChangeStart: widget.onChangeStart == null
                          ? null
                          : (_) => widget.onChangeStart!(),
                      onChanged: widget.onChanged,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildValueControl(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    if (_isEditing) {
      return SizedBox(
        width: 68,
        height: 24,
        child: TextField(
          controller: _editController,
          focusNode: _editFocusNode,
          textAlign: TextAlign.right,
          textInputAction: TextInputAction.done,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: textTheme.labelSmall?.copyWith(
            color: colorScheme.onSurface,
            fontSize: 12,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: colorScheme.surface,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 6,
              vertical: 4,
            ),
            suffixText: widget.unit == 'ratio' ? '%' : null,
            suffixStyle: textTheme.labelSmall?.copyWith(
              color: colorScheme.onSurfaceVariant,
              fontSize: 11,
            ),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(5),
              borderSide: BorderSide(color: colorScheme.primary, width: 1.2),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(5),
              borderSide: BorderSide(color: colorScheme.primary, width: 1.2),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(5),
              borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
            ),
          ),
          onSubmitted: (_) => _commitEdit(),
        ),
      );
    }

    return Tooltip(
      message: '点击直接编辑数值',
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        onEnter: (_) => setState(() => _valueHovered = true),
        onExit: (_) => setState(() => _valueHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _startEditing,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 100),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: _valueHovered
                  ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.85)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(5),
              border: Border.all(
                color: _valueHovered
                    ? colorScheme.outlineVariant
                    : Colors.transparent,
              ),
            ),
            child: Text(
              widget.valueLabel,
              style: textTheme.labelSmall?.copyWith(
                color: _valueHovered || _isActive
                    ? colorScheme.primary
                    : colorScheme.onSurfaceVariant,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
