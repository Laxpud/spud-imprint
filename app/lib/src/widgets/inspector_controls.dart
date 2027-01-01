import 'dart:async';
import 'dart:math' as math;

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
    final textTheme = Theme.of(context).textTheme;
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
              style: (textTheme.bodySmall ?? const TextStyle()).copyWith(
                fontSize: 12,
                height: 1.15,
                letterSpacing: 0,
                fontWeight: FontWeight.w400,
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
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final textTheme = theme.textTheme;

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
                  style: (textTheme.bodySmall ?? const TextStyle()).copyWith(
                    fontSize: 12,
                    height: 1.15,
                    letterSpacing: 0,
                    fontWeight: FontWeight.w400,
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
/// - Click-to-activate focus state (clean container border highlight without
///   extra text badges) that enables vertical/horizontal mouse-wheel fine
///   adjustment without scrolling ancestor scroll views.
/// - Double-tap on the circular slider thumb (or label) to reset to
///   [defaultValue] or invoke [onReset].
/// - Lightroom-style unified `[-]` `[value]` `[+]` header controls where the
///   numeric value box preserves identical outer geometry across resting,
///   hover, and inline-editing states.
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
    this.defaultValue,
    this.onChangeStart,
    this.onChangeEnd,
    this.onCommitted,
    this.onReset,
  });

  static const Key containerKey = ValueKey<String>(
    'precision-slider-container',
  );
  static const Key valueBoxKey = ValueKey<String>('precision-slider-value-box');
  static const Key decrementButtonKey = ValueKey<String>(
    'precision-slider-decrement',
  );
  static const Key incrementButtonKey = ValueKey<String>(
    'precision-slider-increment',
  );

  static const double _kSliderOverlayRadius = 14.0;
  static const double _kSliderThumbRadius = 8.0;
  static const double _kThumbDoubleTapHitRadius = 20.0;
  static const double _kThumbDoubleTapSlop = 14.0;
  static const double _kThumbDragCancelSlop = 8.0;
  static const Duration _kThumbDoubleTapTimeout = Duration(milliseconds: 350);

  static const double _kControlHeight = 24.0;
  static const double _kValueBoxWidth = 60.0;
  static const double _kStepperButtonWidth = 22.0;
  static const double _kControlRadius = 5.0;

  final String label;
  final double value;
  final double min;
  final double max;
  final String valueLabel;
  final String unit;
  final double? step;
  final double? defaultValue;
  final VoidCallback? onChangeStart;
  final ValueChanged<double> onChanged;
  final ValueChanged<double>? onChangeEnd;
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

  /// Computes the circular thumb center X coordinate inside a [Slider] of width
  /// [sliderWidth] using the same track inset formula as [RoundedRectSliderTrackShape].
  static double computeThumbCenterX({
    required double sliderWidth,
    required double value,
    required double min,
    required double max,
    EdgeInsets? sliderPadding,
    TextDirection textDirection = TextDirection.ltr,
  }) {
    final clamped = value.clamp(min, max).toDouble();
    final span = max - min;
    final t = span > 0 ? ((clamped - min) / span).clamp(0.0, 1.0) : 0.0;
    final visualT = textDirection == TextDirection.rtl ? 1.0 - t : t;
    final defaultInset = math.max(_kSliderOverlayRadius, _kSliderThumbRadius);
    final leftInset = sliderPadding?.left ?? defaultInset;
    final rightInset = sliderPadding?.right ?? defaultInset;
    final trackWidth = math.max(0.0, sliderWidth - leftInset - rightInset);
    return leftInset + visualT * trackWidth;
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

  Timer? _thumbDoubleTapTimer;
  Offset? _lastThumbDownPosition;
  Duration? _lastThumbDownTimeStamp;
  bool _lastThumbDownWasOnThumb = false;
  int? _suppressedPointer;
  bool _suppressSliderCallbacks = false;

  double get _effectiveStep {
    if (widget.step != null) return widget.step!;
    if (widget.unit == 'ratio') return 0.001;
    if (widget.unit == 'px') return 1.0;
    return 0.5;
  }

  bool get _canReset => widget.onReset != null || widget.defaultValue != null;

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
    _resetThumbTapTracking();
    _sliderFocusNode
      ..removeListener(_onSliderFocusChanged)
      ..dispose();
    _editFocusNode
      ..removeListener(_onEditFocusChanged)
      ..dispose();
    _editController.dispose();
    super.dispose();
  }

  void _resetThumbTapTracking() {
    _thumbDoubleTapTimer?.cancel();
    _thumbDoubleTapTimer = null;
    _lastThumbDownPosition = null;
    _lastThumbDownTimeStamp = null;
    _lastThumbDownWasOnThumb = false;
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

  void _commitDiscreteValue(double nextValue) {
    final cleaned = (nextValue * 1000000).round() / 1000000;
    final clamped = cleaned.clamp(widget.min, widget.max).toDouble();
    if ((clamped - widget.value).abs() < 1e-9) return;

    widget.onChangeStart?.call();
    widget.onChanged(clamped);
    widget.onChangeEnd?.call(clamped);
    widget.onCommitted?.call(clamped);
  }

  void _triggerReset() {
    _resetThumbTapTracking();
    if (widget.onReset != null) {
      widget.onReset!();
      if (widget.defaultValue != null) {
        final target = widget.defaultValue!
            .clamp(widget.min, widget.max)
            .toDouble();
        if ((target - widget.value).abs() >= 1e-9) {
          widget.onChangeEnd?.call(target);
        }
      }
      return;
    }
    if (widget.defaultValue != null) {
      _commitDiscreteValue(widget.defaultValue!);
    }
  }

  void _handleSliderPointerDown(
    BuildContext context,
    PointerDownEvent event,
    double sliderWidth,
  ) {
    if (_suppressedPointer == null) {
      _suppressSliderCallbacks = false;
    }
    _activateSlider();

    final isPrimary =
        (event.buttons & kPrimaryButton) != 0 ||
        (event.kind != PointerDeviceKind.mouse && event.buttons == 0);
    if (!isPrimary || !_canReset) {
      _resetThumbTapTracking();
      return;
    }

    final textDirection = Directionality.of(context);
    final resolvedPadding = SliderTheme.of(
      context,
    ).padding?.resolve(textDirection);
    final thumbCenterX = PrecisionSlider.computeThumbCenterX(
      sliderWidth: sliderWidth,
      value: widget.value,
      min: widget.min,
      max: widget.max,
      sliderPadding: resolvedPadding,
      textDirection: textDirection,
    );
    final hitThumb =
        (event.localPosition.dx - thumbCenterX).abs() <=
        PrecisionSlider._kThumbDoubleTapHitRadius;

    final lastPos = _lastThumbDownPosition;
    final withinTime =
        _thumbDoubleTapTimer?.isActive == true &&
        (_lastThumbDownTimeStamp == null ||
            event.timeStamp == Duration.zero ||
            _lastThumbDownTimeStamp == Duration.zero ||
            (event.timeStamp - _lastThumbDownTimeStamp!) <=
                PrecisionSlider._kThumbDoubleTapTimeout);
    final withinSlop =
        lastPos != null &&
        (event.localPosition - lastPos).distance <=
            PrecisionSlider._kThumbDoubleTapSlop;

    if (_lastThumbDownWasOnThumb && hitThumb && withinTime && withinSlop) {
      _resetThumbTapTracking();
      _suppressedPointer = event.pointer;
      _suppressSliderCallbacks = true;
      _triggerReset();
      return;
    }

    _resetThumbTapTracking();
    if (hitThumb) {
      _lastThumbDownPosition = event.localPosition;
      _lastThumbDownTimeStamp = event.timeStamp;
      _lastThumbDownWasOnThumb = true;
      _thumbDoubleTapTimer = Timer(
        PrecisionSlider._kThumbDoubleTapTimeout,
        _resetThumbTapTracking,
      );
    }
  }

  void _handleSliderPointerMove(PointerMoveEvent event) {
    final lastPos = _lastThumbDownPosition;
    if (lastPos != null &&
        (event.localPosition - lastPos).distance >
            PrecisionSlider._kThumbDragCancelSlop) {
      _resetThumbTapTracking();
    }
  }

  void _handleSliderPointerUpOrCancel(PointerEvent event) {
    if (_suppressedPointer == event.pointer) {
      _suppressedPointer = null;
      Future<void>.microtask(() {
        if (_suppressedPointer == null) {
          _suppressSliderCallbacks = false;
        }
      });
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

  void _stepBy(double direction) {
    _resetThumbTapTracking();
    var baseValue = widget.value;
    if (_isEditing) {
      final parsed = _commitEdit(notify: false);
      if (parsed != null) {
        baseValue = parsed;
      }
    }
    _activateSlider();

    final raw = baseValue + direction * _effectiveStep;
    final cleaned = (raw * 1000000).round() / 1000000;
    final clamped = cleaned.clamp(widget.min, widget.max).toDouble();
    if ((clamped - widget.value).abs() < 1e-9) return;

    _commitDiscreteValue(clamped);
  }

  String _editableTextForValue() {
    if (widget.unit == 'ratio') {
      return (widget.value * 100).toStringAsFixed(1);
    }
    return widget.value.toStringAsFixed(widget.unit == 'px' ? 0 : 1);
  }

  void _startEditing() {
    if (_isEditing) return;
    _resetThumbTapTracking();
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
        _editController.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _editController.text.length,
        );
      }
    });
  }

  double? _commitEdit({bool notify = true}) {
    if (!_isEditing) return null;
    final raw = _editController.text;
    setState(() {
      _isEditing = false;
    });
    if (_editFocusNode.hasFocus) {
      _editFocusNode.unfocus();
    }

    final parsed = PrecisionSlider.parseNumericInput(raw, unit: widget.unit);
    if (parsed == null) return null;
    final cleaned = (parsed * 1000000).round() / 1000000;
    final clamped = cleaned.clamp(widget.min, widget.max).toDouble();
    if (notify) {
      _commitDiscreteValue(clamped);
    }
    return clamped;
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
          key: PrecisionSlider.containerKey,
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
                height: PrecisionSlider._kControlHeight,
                child: Row(
                  children: [
                    Expanded(
                      child: Tooltip(
                        message: _canReset ? '双击圆形滑块恢复默认值' : '',
                        waitDuration: const Duration(milliseconds: 600),
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (_) => _activateSlider(),
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onDoubleTap: _canReset ? _triggerReset : null,
                            child: Align(
                              alignment: Alignment.centerLeft,
                              child: Text(
                                widget.label,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: (textTheme.bodySmall ?? const TextStyle())
                                    .copyWith(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w400,
                                  color: _isActive
                                      ? colorScheme.primary
                                      : colorScheme.onSurface,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    _buildStepperValueGroup(context, colorScheme, textTheme),
                  ],
                ),
              ),
              LayoutBuilder(
                builder: (context, constraints) {
                  return Listener(
                    behavior: HitTestBehavior.translucent,
                    onPointerDown: (event) => _handleSliderPointerDown(
                      context,
                      event,
                      constraints.maxWidth,
                    ),
                    onPointerMove: _handleSliderPointerMove,
                    onPointerUp: _handleSliderPointerUpOrCancel,
                    onPointerCancel: _handleSliderPointerUpOrCancel,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: PrecisionSlider._kSliderOverlayRadius,
                        ),
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius:
                              PrecisionSlider._kSliderThumbRadius,
                        ),
                        trackShape: const RoundedRectSliderTrackShape(),
                        trackHeight: 3,
                      ),
                      child: SizedBox(
                        height: 32,
                        child: Slider(
                          focusNode: _sliderFocusNode,
                          value: widget.value
                              .clamp(widget.min, widget.max)
                              .toDouble(),
                          min: widget.min,
                          max: widget.max,
                          onChangeStart: widget.onChangeStart == null
                              ? null
                              : (_) {
                                  if (_suppressSliderCallbacks) return;
                                  widget.onChangeStart!();
                                },
                          onChanged: (v) {
                            if (_suppressSliderCallbacks) return;
                            widget.onChanged(v);
                          },
                          onChangeEnd: widget.onChangeEnd == null
                              ? null
                              : (v) {
                                  if (_suppressSliderCallbacks) return;
                                  widget.onChangeEnd!(v);
                                },
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepperValueGroup(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final canDecrement = widget.value > widget.min + 1e-9;
    final canIncrement = widget.value < widget.max - 1e-9;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _PrecisionStepperButton(
          key: PrecisionSlider.decrementButtonKey,
          icon: Icons.remove,
          tooltip: '减少',
          enabled: canDecrement,
          onPressed: () => _stepBy(-1),
        ),
        const SizedBox(width: 3),
        _buildValueControl(context, colorScheme, textTheme),
        const SizedBox(width: 3),
        _PrecisionStepperButton(
          key: PrecisionSlider.incrementButtonKey,
          icon: Icons.add,
          tooltip: '增加',
          enabled: canIncrement,
          onPressed: () => _stepBy(1),
        ),
      ],
    );
  }

  Widget _buildValueControl(
    BuildContext context,
    ColorScheme colorScheme,
    TextTheme textTheme,
  ) {
    final valueTextStyle = (textTheme.bodySmall ?? const TextStyle()).copyWith(
      fontSize: 12,
      fontWeight: FontWeight.w400,
      letterSpacing: 0,
      height: 1.2,
      color: _isEditing
          ? colorScheme.onSurface
          : (_valueHovered || _isActive)
          ? colorScheme.primary
          : colorScheme.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    const valueStrutStyle = StrutStyle(
      fontSize: 12,
      height: 1.2,
      forceStrutHeight: true,
    );

    return Tooltip(
      message: _isEditing ? '' : '点击直接编辑数值',
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        onEnter: (_) => setState(() => _valueHovered = true),
        onExit: (_) => setState(() => _valueHovered = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _isEditing ? null : _startEditing,
          child: AnimatedContainer(
            key: PrecisionSlider.valueBoxKey,
            duration: const Duration(milliseconds: 100),
            width: PrecisionSlider._kValueBoxWidth,
            height: PrecisionSlider._kControlHeight,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            alignment: Alignment.centerRight,
            decoration: BoxDecoration(
              color: _isEditing
                  ? colorScheme.surface
                  : _valueHovered
                  ? colorScheme.surfaceContainerHighest.withValues(alpha: 0.85)
                  : colorScheme.surface.withValues(alpha: 0.72),
              borderRadius: BorderRadius.circular(
                PrecisionSlider._kControlRadius,
              ),
              border: Border.all(
                color: _isEditing
                    ? colorScheme.primary
                    : _valueHovered
                    ? colorScheme.primary.withValues(alpha: 0.55)
                    : colorScheme.outlineVariant.withValues(alpha: 0.8),
                width: 1.0,
              ),
              boxShadow: _isEditing
                  ? [
                      BoxShadow(
                        color: colorScheme.primary.withValues(alpha: 0.22),
                        blurRadius: 0,
                        spreadRadius: 1.0,
                      ),
                    ]
                  : null,
            ),
            child: _isEditing
                ? Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: Transform.translate(
                          offset: Offset(widget.unit == 'ratio' ? 1.5 : 0.0, 0),
                          child: Theme(
                            data: Theme.of(
                              context,
                            ).copyWith(visualDensity: VisualDensity.standard),
                            child: TextField(
                              controller: _editController,
                              focusNode: _editFocusNode,
                              textAlign: TextAlign.right,
                              textAlignVertical: TextAlignVertical.center,
                              textInputAction: TextInputAction.done,
                              keyboardType:
                                  const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                              maxLines: 1,
                              style: valueTextStyle,
                              strutStyle: valueStrutStyle,
                              cursorHeight: 13,
                              cursorWidth: 1.0,
                              scrollPadding: EdgeInsets.zero,
                              decoration: const InputDecoration(
                                isCollapsed: true,
                                isDense: true,
                                contentPadding: EdgeInsets.zero,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                              ),
                              onSubmitted: (_) => _commitEdit(),
                            ),
                          ),
                        ),
                      ),
                      if (widget.unit == 'ratio')
                        Text(
                          '%',
                          maxLines: 1,
                          softWrap: false,
                          strutStyle: valueStrutStyle,
                          style: valueTextStyle.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  )
                : Text(
                    widget.valueLabel,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.clip,
                    textAlign: TextAlign.right,
                    strutStyle: valueStrutStyle,
                    style: valueTextStyle,
                  ),
          ),
        ),
      ),
    );
  }
}

class _PrecisionStepperButton extends StatefulWidget {
  const _PrecisionStepperButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.enabled,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final bool enabled;
  final VoidCallback onPressed;

  @override
  State<_PrecisionStepperButton> createState() =>
      _PrecisionStepperButtonState();
}

class _PrecisionStepperButtonState extends State<_PrecisionStepperButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final enabled = widget.enabled;

    final Color bgColor;
    final Color borderColor;
    final Color iconColor;
    if (!enabled) {
      bgColor = colorScheme.surfaceContainerLow.withValues(alpha: 0.45);
      borderColor = colorScheme.outlineVariant.withValues(alpha: 0.45);
      iconColor = colorScheme.onSurface.withValues(alpha: 0.28);
    } else if (_pressed) {
      bgColor = colorScheme.primaryContainer.withValues(alpha: 0.55);
      borderColor = colorScheme.primary.withValues(alpha: 0.7);
      iconColor = colorScheme.primary;
    } else if (_hovered) {
      bgColor = colorScheme.surfaceContainerHighest.withValues(alpha: 0.9);
      borderColor = colorScheme.primary.withValues(alpha: 0.55);
      iconColor = colorScheme.primary;
    } else {
      bgColor = colorScheme.surface.withValues(alpha: 0.72);
      borderColor = colorScheme.outlineVariant.withValues(alpha: 0.8);
      iconColor = colorScheme.onSurfaceVariant;
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.tooltip,
      child: Tooltip(
        message: enabled ? widget.tooltip : '',
        waitDuration: const Duration(milliseconds: 500),
        child: MouseRegion(
          cursor: enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.basic,
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() {
            _hovered = false;
            _pressed = false;
          }),
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
            onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
            onTapCancel: enabled
                ? () => setState(() => _pressed = false)
                : null,
            onTap: enabled ? widget.onPressed : null,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 90),
              width: PrecisionSlider._kStepperButtonWidth,
              height: PrecisionSlider._kControlHeight,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: bgColor,
                borderRadius: BorderRadius.circular(
                  PrecisionSlider._kControlRadius,
                ),
                border: Border.all(color: borderColor, width: 1.0),
              ),
              child: Icon(widget.icon, size: 13, color: iconColor),
            ),
          ),
        ),
      ),
    );
  }
}
