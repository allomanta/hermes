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
  );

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
    if (status == AnimationStatus.forward ||
        status == AnimationStatus.completed) {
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
    if (!widget.swipeToReveal) {
      return Row(
        children: [
          widget.rail,
          Expanded(child: widget.child),
        ],
      );
    }
    return AnimatedBuilder(
      animation: _reveal,
      builder: (context, child) {
        final sign = (_reveal.value >= 0.5 ? -1 : 1) * _direction;
        return RawGestureDetector(
          gestures: {
            HorizontalSwipeRecognizer:
                GestureRecognizerFactoryWithHandlers<HorizontalSwipeRecognizer>(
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
                key: const Key('swipe_reveal_rail'),
                width: widget.railWidth * _reveal.value,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: AlignmentDirectional.centerEnd,
                    minWidth: widget.railWidth,
                    maxWidth: widget.railWidth,
                    child: widget.rail,
                  ),
                ),
              ),
              Expanded(child: child!),
            ],
          ),
        );
      },
      child: widget.child,
    );
  }
}
