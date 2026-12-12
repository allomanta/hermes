import 'package:flutter/widgets.dart';

class StopScrollOnPointerDown extends StatefulWidget {
  const StopScrollOnPointerDown({
    required this.controller,
    required this.child,
    super.key,
  });

  final ScrollController controller;
  final Widget child;

  @override
  State<StopScrollOnPointerDown> createState() =>
      _StopScrollOnPointerDownState();
}

class _StopScrollOnPointerDownState extends State<StopScrollOnPointerDown> {
  final _pointers = <int>{};

  void _onDown(PointerDownEvent event) {
    final coasting = _pointers.isEmpty;
    _pointers.add(event.pointer);
    final controller = widget.controller;
    if (!coasting || !controller.hasClients) return;
    for (final position in controller.positions) {
      if (position.isScrollingNotifier.value) position.jumpTo(position.pixels);
    }
  }

  void _onUp(PointerEvent event) => _pointers.remove(event.pointer);

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _onDown,
    onPointerUp: _onUp,
    onPointerCancel: _onUp,
    child: widget.child,
  );
}
