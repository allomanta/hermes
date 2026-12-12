import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

class SecondaryClickDetector extends StatelessWidget {
  const SecondaryClickDetector({
    required this.onSecondaryTapUp,
    required this.child,
    this.enabled,
    super.key,
  });

  final GestureTapUpCallback onSecondaryTapUp;
  final bool Function()? enabled;
  final Widget child;

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    gestures: {
      _EagerSecondaryTapRecognizer:
          GestureRecognizerFactoryWithHandlers<_EagerSecondaryTapRecognizer>(
            () => _EagerSecondaryTapRecognizer(debugOwner: this),
            (recognizer) => recognizer
              ..enabled = enabled
              ..onSecondaryTapUp = onSecondaryTapUp,
          ),
    },
    child: child,
  );
}

class _EagerSecondaryTapRecognizer extends TapGestureRecognizer {
  _EagerSecondaryTapRecognizer({super.debugOwner});

  bool Function()? enabled;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (enabled?.call() ?? true) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}
