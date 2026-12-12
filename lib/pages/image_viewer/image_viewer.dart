// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:flutter/services.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/pages/image_viewer/image_viewer_view.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/show_scaffold_dialog.dart';
import 'package:hermes/widgets/share_scaffold_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../utils/matrix_sdk_extensions/event_extension.dart';

class ImageViewer extends StatefulWidget {
  final Event event;
  final Timeline? timeline;
  final BuildContext outerContext;

  const ImageViewer(
    this.event, {
    required this.outerContext,
    this.timeline,
    super.key,
  });

  @override
  ImageViewerController createState() => ImageViewerController();
}

class ImageViewerController extends State<ImageViewer>
    with SingleTickerProviderStateMixin {
  final FocusNode focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    allEvents =
        widget.timeline?.events
            .where(
              (event) => {
                MessageTypes.Image,
                MessageTypes.Sticker,
                if (PlatformInfos.supportsVideoPlayer) MessageTypes.Video,
              }.contains(event.messageType),
            )
            .toList()
            .reversed
            .toList() ??
        [widget.event];
    var index = allEvents.indexWhere(
      (event) => event.eventId == widget.event.eventId,
    );
    if (index < 0) index = 0;
    pageController = PageController(initialPage: index);
  }

  late final PageController pageController;

  late final List<Event> allEvents;

  final zoomed = ValueNotifier<bool>(false);
  final _zoom = <String, TransformationController>{};

  TransformationController zoomFor(Event event) =>
      _zoom[event.eventId] ??= TransformationController()
        ..addListener(_updateZoomed);

  void _updateZoomed() {
    final current = allEvents.elementAtOrNull(_index);
    zoomed.value =
        (_zoom[current?.eventId]?.value.getMaxScaleOnAxis() ?? 1) > 1.01;
  }

  void onPageChanged(int _) => _updateZoomed();

  static const doubleTapScale = 2.5;

  late final _zoomAnimation = AnimationController(
    vsync: this,
    duration: PantheonThemes.animationDuration,
  );

  VoidCallback? _zoomUpdate;

  void stopZoomAnimation(_) => _zoomAnimation.stop();

  void toggleZoom(Event event, Offset focalPoint) {
    final zoom = zoomFor(event);
    final end = zoom.value.getMaxScaleOnAxis() > 1.01
        ? Matrix4.identity()
        : Matrix4.translationValues(
            -focalPoint.dx * (doubleTapScale - 1),
            -focalPoint.dy * (doubleTapScale - 1),
            0,
          ).multiplied(
            Matrix4.diagonal3Values(doubleTapScale, doubleTapScale, 1),
          );
    final tween = Matrix4Tween(
      begin: zoom.value,
      end: end,
    ).chain(CurveTween(curve: PantheonThemes.animationCurve));
    final previous = _zoomUpdate;
    if (previous != null) _zoomAnimation.removeListener(previous);
    _zoomUpdate = () => zoom.value = tween.evaluate(_zoomAnimation);
    _zoomAnimation
      ..addListener(_zoomUpdate!)
      ..forward(from: 0);
  }

  KeyEventResult onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.escape:
        Navigator.of(context).pop();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowUp:
      case LogicalKeyboardKey.keyK:
        if (canGoBack) prevImage();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.keyJ:
      case LogicalKeyboardKey.arrowDown:
        if (canGoNext) nextImage();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  Future<void> prevImage() async {
    await pageController.previousPage(
      duration: PantheonThemes.animationDuration,
      curve: PantheonThemes.animationCurve,
    );
    if (!mounted) return;
    setState(() {});
  }

  Future<void> nextImage() async {
    await pageController.nextPage(
      duration: PantheonThemes.animationDuration,
      curve: PantheonThemes.animationCurve,
    );
    if (!mounted) return;
    setState(() {});
  }

  int get _index => pageController.page?.toInt() ?? 0;

  Event get currentEvent => allEvents[_index];

  bool get canGoNext => _index < allEvents.length - 1;

  bool get canGoBack => _index > 0;

  /// Forward this image to another room.
  void forwardAction() => showScaffoldDialog(
    context: context,
    builder: (context) => ShareScaffoldDialog(
      items: [
        ContentShareItem(currentEvent.content.copy()..remove('m.relates_to')),
      ],
    ),
  );

  /// Save this file with a system call.
  void saveFileAction(BuildContext context) => currentEvent.saveFile(context);

  /// Save this file with a system call.
  void shareFileAction(BuildContext context) => currentEvent.shareFile(context);

  static const maxScaleFactor = 1.5;

  /// Go back if user swiped it away
  void onInteractionEnds(ScaleEndDetails endDetails) {
    if (!PlatformInfos.usesTouchscreen) {
      if (endDetails.velocity.pixelsPerSecond.dy >
          MediaQuery.sizeOf(context).height * maxScaleFactor) {
        Navigator.of(context, rootNavigator: false).pop();
      }
    }
  }

  @override
  void dispose() {
    focusNode.dispose();
    pageController.dispose();
    _zoomAnimation.dispose();
    zoomed.dispose();
    for (final zoom in _zoom.values) {
      zoom.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ImageViewerView(this);
}
