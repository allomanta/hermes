import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:hermes/config/themes.dart';
import 'package:hermes/utils/horizontal_swipe_recognizer.dart';
import 'package:material_ui/material_ui.dart';

class SwipeRevealRail extends StatefulWidget {
  const SwipeRevealRail({
    required this.rail,
    required this.child,
    required this.swipeToReveal,
    this.railWidth = PantheonThemes.navRailWidth - 8,
    super.key,
  });

  static const flingVelocity = 300.0;

  static Animation<double> revealOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_RevealScope>()?.reveal ??
      kAlwaysCompleteAnimation;

  final Widget rail;
  final Widget child;
  final bool swipeToReveal;
  final double railWidth;

  @override
  State<SwipeRevealRail> createState() => _SwipeRevealRailState();
}

class _SwipeRevealRailState extends State<SwipeRevealRail>
    with SingleTickerProviderStateMixin {
  late final _reveal = AnimationController(
    vsync: this,
    duration: PantheonThemes.animationDuration,
    value: widget.swipeToReveal ? 0 : 1,
  );

  @override
  void didUpdateWidget(SwipeRevealRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.swipeToReveal == widget.swipeToReveal) return;
    widget.swipeToReveal ? _reveal.reverse() : _reveal.forward();
  }

  int get _direction =>
      Directionality.of(context) == TextDirection.ltr ? 1 : -1;

  void _onUpdate(DragUpdateDetails details) =>
      _reveal.value += details.delta.dx * _direction / widget.railWidth;

  void _onEnd(DragEndDetails details) {
    final velocity = (details.primaryVelocity ?? 0) * _direction;
    final open = velocity.abs() > SwipeRevealRail.flingVelocity
        ? velocity > 0
        : _reveal.value > 0.5;
    open ? _reveal.forward() : _reveal.reverse();
  }

  Animation<double>? _coveredBy;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final secondary = ModalRoute.of(context)?.secondaryAnimation;
    if (identical(secondary, _coveredBy)) return;
    _coveredBy?.removeStatusListener(_onCovered);
    _coveredBy = secondary?..addStatusListener(_onCovered);
  }

  void _onCovered(AnimationStatus status) {
    if (widget.swipeToReveal &&
        (status == AnimationStatus.forward ||
            status == AnimationStatus.completed)) {
      _reveal.value = 0;
    }
  }

  @override
  void dispose() {
    _coveredBy?.removeStatusListener(_onCovered);
    _reveal.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = _RevealScope(reveal: _reveal, child: widget.child);
    return AnimatedBuilder(
      animation: _reveal,
      builder: (context, child) {
        final full = !widget.swipeToReveal && _reveal.isCompleted;
        final sign = (_reveal.value >= 0.5 ? -1 : 1) * _direction;
        return RawGestureDetector(
          gestures: {
            if (widget.swipeToReveal)
              HorizontalSwipeRecognizer:
                  GestureRecognizerFactoryWithHandlers<
                    HorizontalSwipeRecognizer
                  >(
                    () => HorizontalSwipeRecognizer(
                      allowedSign: sign,
                      allowedPointerKinds:
                          HorizontalSwipeRecognizer.touchPointerKinds,
                    ),
                    (recognizer) => recognizer
                      ..allowedSign = sign
                      ..onStart = ((_) => _reveal.stop())
                      ..onUpdate = _onUpdate
                      ..onEnd = _onEnd,
                  ),
          },
          child: Row(
            children: [
              SizedBox(
                key: full ? null : const Key('swipe_reveal_rail'),
                width: full ? null : widget.railWidth * _reveal.value,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: AlignmentDirectional.centerEnd,
                    fit: OverflowBoxFit.deferToChild,
                    minWidth: full ? null : widget.railWidth,
                    maxWidth: full ? null : widget.railWidth,
                    child: widget.rail,
                  ),
                ),
              ),
              Expanded(child: child!),
            ],
          ),
        );
      },
      child: child,
    );
  }
}

class _RevealScope extends InheritedWidget {
  const _RevealScope({required this.reveal, required super.child});

  final Animation<double> reveal;

  @override
  bool updateShouldNotify(_RevealScope oldWidget) => reveal != oldWidget.reveal;
}
