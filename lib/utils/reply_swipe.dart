import 'package:flutter/services.dart';
import 'package:hermes/utils/horizontal_swipe_recognizer.dart';
import 'package:material_ui/material_ui.dart';

typedef ReplyBackgroundBuilder =
    Widget Function(
      BuildContext context,
      bool movesRight,
      double progress, // 0..1, reaches 1 at the reply threshold
    );

/// Swipe-to-reply that animates the child, fires [onReply] once threshold
/// is crossed, then snaps back. Rejects early if initial motion is the
/// opposite direction so parents can win the arena.
class ReplySwipe extends StatefulWidget {
  const ReplySwipe({
    super.key,
    required this.child,
    required this.onReply,
    this.rightToLeft = false,
    this.thresholdPx = 56.0,
    this.maxDragPx = 96.0,
    this.hapticOnThreshold = true,
    this.backgroundBuilder,
    this.translateChild = true,
  });

  final Widget child;

  final bool translateChild;

  final VoidCallback onReply;

  final bool rightToLeft;
  final double thresholdPx;
  final double maxDragPx;
  final bool hapticOnThreshold;

  final ReplyBackgroundBuilder? backgroundBuilder;

  @override
  State<ReplySwipe> createState() => _ReplySwipeState();
}

class _ReplySwipeState extends State<ReplySwipe>
    with SingleTickerProviderStateMixin {
  double _dragX = 0.0; // >= 0
  bool _thresholdBuzzed = false;
  double _snapBackFrom = 0.0;
  late final AnimationController _snapBackAnimation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 180),
  )..addListener(_onSnapBackTick);

  void _setDragX(double v) {
    final clamped = v.clamp(0.0, widget.maxDragPx);
    if (clamped != _dragX) {
      setState(() => _dragX = clamped);
      final crossed = _dragX >= widget.thresholdPx;
      if (widget.hapticOnThreshold && crossed && !_thresholdBuzzed) {
        _thresholdBuzzed = true;
        HapticFeedback.lightImpact();
      }
      if (!crossed) _thresholdBuzzed = false;
    }
  }

  void _onSnapBackTick() => setState(
    () => _dragX =
        _snapBackFrom *
        (1 - Curves.easeOut.transform(_snapBackAnimation.value)),
  );

  void _snapBack() {
    _thresholdBuzzed = false;
    if (_dragX == 0.0) return;
    _snapBackFrom = _dragX;
    _snapBackAnimation.forward(from: 0.0);
  }

  @override
  void dispose() {
    _snapBackAnimation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ltr = Directionality.of(context) == TextDirection.ltr;
    final movesRight = ltr != widget.rightToLeft;
    final allowedSign = movesRight ? 1 : -1;
    final sign = allowedSign.toDouble();
    final progress = (_dragX / widget.thresholdPx).clamp(0.0, 1.0);
    final backgroundBuilder = widget.backgroundBuilder ?? _defaultBackground;

    return RawGestureDetector(
      gestures: {
        HorizontalSwipeRecognizer:
            GestureRecognizerFactoryWithHandlers<HorizontalSwipeRecognizer>(
              () => HorizontalSwipeRecognizer(
                allowedSign: allowedSign,
                allowedPointerKinds:
                    HorizontalSwipeRecognizer.touchPointerKinds,
              ),
              (rec) {
                rec.allowedSign = allowedSign;

                rec
                  ..onStart = (details) {
                    _snapBackAnimation.stop();
                  }
                  ..onUpdate = (details) {
                    final delta = details.delta.dx * sign;
                    if (delta >= 0) {
                      _setDragX(_dragX + delta);
                    } else {
                      final next = _dragX + delta;
                      _setDragX(next >= 0 ? next : 0.0);
                    }
                  }
                  ..onEnd = (_) {
                    final triggered =
                        !rec.lastPointerCancelled &&
                        _dragX >= widget.thresholdPx;
                    if (triggered) widget.onReply();
                    _snapBack();
                  }
                  ..onCancel = _snapBack;
              },
            ),
      },
      child: _ReplySwipeScope(
        offset: Offset(sign * _dragX, 0),
        progress: progress,
        movesRight: movesRight,
        background: backgroundBuilder,
        child: widget.translateChild
            ? ReplySwipeOffset(child: widget.child)
            : widget.child,
      ),
    );
  }
}

class _ReplySwipeScope extends InheritedWidget {
  const _ReplySwipeScope({
    required this.offset,
    required this.progress,
    required this.movesRight,
    required this.background,
    required super.child,
  });

  final Offset offset;
  final double progress;
  final bool movesRight;
  final ReplyBackgroundBuilder background;

  @override
  bool updateShouldNotify(_ReplySwipeScope oldWidget) =>
      offset != oldWidget.offset ||
      movesRight != oldWidget.movesRight ||
      background != oldWidget.background;
}

class ReplySwipeOffset extends StatelessWidget {
  const ReplySwipeOffset({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final swipe = context
        .dependOnInheritedWidgetOfExactType<_ReplySwipeScope>();
    if (swipe == null) return child;
    return Stack(
      alignment: Alignment.center,
      children: [
        if (swipe.offset != Offset.zero)
          Positioned.fill(
            child: swipe.background(context, swipe.movesRight, swipe.progress),
          ),
        Transform.translate(offset: swipe.offset, child: child),
      ],
    );
  }
}

Widget _defaultBackground(
  BuildContext context,
  bool movesRight,
  double progress,
) {
  final theme = Theme.of(context);
  return Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16.0),
    child: Align(
      alignment: movesRight ? Alignment.centerLeft : Alignment.centerRight,
      child: Opacity(
        opacity: progress,
        child: Transform.scale(
          scale: 0.1 + progress * 0.6,
          child: Material(
            color: theme.colorScheme.primaryContainer,
            shape: const CircleBorder(),
            child: Padding(
              padding: const EdgeInsets.all(8.0),
              child: Icon(
                Icons.reply_outlined,
                color: theme.colorScheme.onPrimaryContainer,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
