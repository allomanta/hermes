import 'dart:math' as math;

import 'package:flutter/gestures.dart' show VelocityTracker, kTouchSlop;
import 'package:flutter/services.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat/events/html_message.dart';
import 'package:hermes/utils/markdown_formatting.dart';
import 'package:hermes/utils/matrix_sdk_extensions/room_send_text_extension.dart';
import 'package:hermes/utils/url_launcher.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class FullScreenComposerRoute extends PopupRoute<bool> {
  FullScreenComposerRoute({
    required this.sourceRect,
    required this.fieldBuilder,
    required this.color,
    required this.textController,
    required this.room,
  });

  final Rect? Function() sourceRect;
  final Widget Function(FocusNode focusNode) fieldBuilder;
  final Color color;
  final TextEditingController textController;
  final Room room;
  final dragOffset = ValueNotifier<double>(0);

  @override
  bool get opaque => false;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get barrierDismissible => false;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => FullScreenComposer(
    dragOffset: dragOffset,
    fieldBuilder: fieldBuilder,
    color: color,
    controller: textController,
    room: room,
  );

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final curved = CurvedAnimation(
      parent: animation,
      curve: Curves.easeOutCubic,
      reverseCurve: Curves.easeInCubic,
    );
    final fade = CurvedAnimation(
      parent: animation,
      curve: const Interval(0.3, 1),
    );
    return LayoutBuilder(
      builder: (context, constraints) => AnimatedBuilder(
        animation: Listenable.merge([curved, dragOffset]),
        builder: (context, child) {
          final full = (Offset.zero & constraints.biggest).shift(
            Offset(0, dragOffset.value),
          );
          final source =
              _localSourceRect(context) ??
              Rect.fromLTWH(0, full.bottom - 56, full.width, 56);
          final t = curved.value;
          final rect = Rect.lerp(source, full, t)!;
          final radius = source.shortestSide / 2 * (1 - t);
          return ClipRRect(
            clipper: _RRectClipper(
              RRect.fromRectAndRadius(rect, Radius.circular(radius)),
            ),
            child: ColoredBox(
              color: color,
              child: Transform.translate(
                offset: Offset(0, dragOffset.value),
                child: child,
              ),
            ),
          );
        },
        child: FadeTransition(opacity: fade, child: child),
      ),
    );
  }

  Rect? _localSourceRect(BuildContext context) {
    final source = sourceRect();
    final overlay = Overlay.maybeOf(context)?.context.findRenderObject();
    if (source == null || overlay is! RenderBox || !overlay.hasSize) {
      return null;
    }
    return Rect.fromPoints(
      overlay.globalToLocal(source.topLeft),
      overlay.globalToLocal(source.bottomRight),
    );
  }

  @override
  void dispose() {
    dragOffset.dispose();
    super.dispose();
  }
}

class _RRectClipper extends CustomClipper<RRect> {
  const _RRectClipper(this.rrect);

  final RRect rrect;

  @override
  RRect getClip(Size size) => rrect;

  @override
  bool shouldReclip(_RRectClipper oldClipper) => oldClipper.rrect != rrect;
}

class FullScreenComposer extends StatefulWidget {
  const FullScreenComposer({
    required this.dragOffset,
    required this.fieldBuilder,
    required this.color,
    required this.controller,
    required this.room,
    super.key,
  });

  static const scrollPhysics = AlwaysScrollableScrollPhysics(
    parent: ClampingScrollPhysics(),
  );
  static const dismissDistance = 120.0;
  static const dismissVelocity = 800.0;

  final ValueNotifier<double> dragOffset;
  final Widget Function(FocusNode focusNode) fieldBuilder;
  final Color color;
  final TextEditingController controller;
  final Room room;

  @override
  State<FullScreenComposer> createState() => _FullScreenComposerState();
}

class _FullScreenComposerState extends State<FullScreenComposer>
    with SingleTickerProviderStateMixin {
  final _focusNode = FocusNode();
  late final _settle = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 200),
  )..addListener(_onSettle);
  double _settleFrom = 0;

  void _onSettle() => widget.dragOffset.value =
      _settleFrom * (1 - Curves.easeOut.transform(_settle.value));

  void _drag(double delta) {
    _settle.stop();
    widget.dragOffset.value = math.max(0, widget.dragOffset.value + delta);
  }

  void _release(double velocity) {
    final offset = widget.dragOffset.value;
    if (offset <= 0) return;
    if (offset > FullScreenComposer.dismissDistance ||
        velocity > FullScreenComposer.dismissVelocity) {
      Navigator.of(context).pop(false);
      return;
    }
    _settleFrom = offset;
    _settle.forward(from: 0);
  }

  bool _textAtTop = true;
  int? _pointer;
  Offset? _pointerStart;
  bool _pulling = false;
  VelocityTracker? _velocity;

  bool _onScroll(ScrollNotification notification) {
    if (notification.metrics.axis == Axis.vertical) {
      _textAtTop = notification.metrics.pixels <= 0;
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _pointerStart = event.position;
    _pulling = false;
    _velocity = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
  }

  void _onPointerMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _velocity?.addPosition(event.timeStamp, event.position);
    if (!_pulling) {
      final moved = event.position - _pointerStart!;
      if (!_textAtTop ||
          moved.dy < kTouchSlop ||
          moved.dy.abs() < moved.dx.abs()) {
        return;
      }
      _pulling = true;
    }
    _drag(event.delta.dy);
  }

  void _onPointerEnd(PointerEvent event) {
    if (event.pointer != _pointer) return;
    final velocity = _velocity?.getVelocity().pixelsPerSecond.dy ?? 0;
    _pointer = null;
    _velocity = null;
    if (_pulling) _release(velocity);
    _pulling = false;
  }

  void _send() => Navigator.of(context).pop(true);

  bool _preview = false;

  void _togglePreview() {
    setState(() => _preview = !_preview);
    _preview ? _focusNode.unfocus() : _focusNode.requestFocus();
  }

  void _format(void Function(TextEditingController) format) {
    format(widget.controller);
    _focusNode.requestFocus();
  }

  Future<void> _link() async {
    final url = await askMarkdownLink(context);
    if (url == null || !mounted) return;
    _format((controller) => linkMarkdown(controller, url));
  }

  @override
  void dispose() {
    _settle.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final theme = Theme.of(context);
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.enter, control: true): _send,
        const SingleActivator(LogicalKeyboardKey.enter, meta: true): _send,
      },
      child: Scaffold(
        backgroundColor: widget.color,
        body: SafeArea(
          child: Column(
            children: [
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onVerticalDragUpdate: (details) => _drag(details.delta.dy),
                onVerticalDragEnd: (details) =>
                    _release(details.primaryVelocity ?? 0),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    children: [
                      Container(
                        margin: const EdgeInsets.only(top: 8),
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.onSurfaceVariant.withAlpha(
                            100,
                          ),
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                      Row(
                        children: [
                          IconButton(
                            key: const Key('composer_close'),
                            tooltip: l10n.close,
                            icon: const Icon(Icons.close_fullscreen),
                            onPressed: () => Navigator.of(context).pop(false),
                          ),
                          Expanded(
                            child: _preview
                                ? const SizedBox.shrink()
                                : TextFieldTapRegion(
                                    child: SingleChildScrollView(
                                      key: const Key('composer_formatting'),
                                      scrollDirection: Axis.horizontal,
                                      child: Row(
                                        children: [
                                          for (final (icon, label, format)
                                              in <
                                                (
                                                  IconData,
                                                  String,
                                                  void Function(
                                                    TextEditingController,
                                                  ),
                                                )
                                              >[
                                                (
                                                  Icons.format_bold,
                                                  l10n.boldText,
                                                  (c) => wrapMarkdown(c, '**'),
                                                ),
                                                (
                                                  Icons.format_italic,
                                                  l10n.italicText,
                                                  (c) => wrapMarkdown(c, '__'),
                                                ),
                                                (
                                                  Icons.format_strikethrough,
                                                  l10n.strikeThrough,
                                                  (c) => wrapMarkdown(c, '~~'),
                                                ),
                                                (
                                                  Icons.code,
                                                  l10n.codeText,
                                                  (c) => wrapMarkdown(c, '`'),
                                                ),
                                                (
                                                  Icons.visibility_off_outlined,
                                                  l10n.spoilerText,
                                                  (c) => wrapMarkdown(c, '||'),
                                                ),
                                                (
                                                  Icons.format_quote,
                                                  l10n.quoteText,
                                                  quoteMarkdown,
                                                ),
                                                (
                                                  Icons.checklist,
                                                  l10n.checkList,
                                                  checklistMarkdown,
                                                ),
                                              ])
                                            IconButton(
                                              tooltip: label,
                                              icon: Icon(icon),
                                              onPressed: () => _format(format),
                                            ),
                                          IconButton(
                                            tooltip: l10n.link,
                                            icon: const Icon(Icons.link),
                                            onPressed: _link,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                          IconButton(
                            key: const Key('composer_preview'),
                            tooltip: _preview ? l10n.edit : l10n.preview,
                            isSelected: _preview,
                            icon: const Icon(Icons.preview_outlined),
                            selectedIcon: const Icon(Icons.edit_outlined),
                            onPressed: _togglePreview,
                          ),
                          IconButton(
                            key: const Key('composer_send'),
                            tooltip: l10n.send,
                            icon: const Icon(Icons.send_outlined),
                            onPressed: _send,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: Listener(
                  onPointerDown: _onPointerDown,
                  onPointerMove: _onPointerMove,
                  onPointerUp: _onPointerEnd,
                  onPointerCancel: _onPointerEnd,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: _onScroll,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: IndexedStack(
                        sizing: StackFit.expand,
                        index: _preview ? 1 : 0,
                        children: [
                          widget.fieldBuilder(_focusNode),
                          _preview
                              ? _MessagePreview(
                                  room: widget.room,
                                  text: widget.controller.text,
                                )
                              : const SizedBox.shrink(),
                        ],
                      ),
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
}

class _MessagePreview extends StatelessWidget {
  const _MessagePreview({required this.room, required this.text});

  final Room room;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurface;
    final html = room.formattedBody(text);
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(AppSettings.fontSizeFactor.value),
      ),
      child: SingleChildScrollView(
        key: const Key('composer_preview_content'),
        physics: FullScreenComposer.scrollPhysics,
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: html == null
            ? Text(
                text,
                style: TextStyle(
                  color: color,
                  fontSize: AppConfig.messageFontSize,
                ),
              )
            : HtmlMessage(
                html: html,
                room: room,
                textColor: color,
                fontSize: AppConfig.messageFontSize,
                linkStyle: TextStyle(
                  color: theme.colorScheme.primary,
                  fontSize: AppConfig.messageFontSize,
                  decoration: TextDecoration.underline,
                  decorationColor: theme.colorScheme.primary,
                ),
                onOpen: (url) => UrlLauncher(context, url.url).launchUrl(),
              ),
      ),
    );
  }
}
