// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'package:hermes/config/app_config.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/pages/chat_list/chat_list.dart';
import 'package:hermes/pages/chat_list/chat_list_header.dart';
import 'package:hermes/pages/chat_list/navigation_rail.dart';
import 'package:hermes/pages/chat_list/start_chat_fab.dart';
import 'package:hermes/pages/chat_list/swipe_reveal_rail.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';

import 'chat_list_body.dart';

class ChatListView extends StatelessWidget {
  final ChatListController controller;

  const ChatListView(this.controller, {super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppSettings.changes,
    builder: (context, _) => _build(context),
  );

  Widget _build(BuildContext context) {
    final oneColumnSpacesMode = !PantheonThemes.isColumnMode(context);
    return PopScope(
      canPop: !controller.isSearchMode && controller.activeSpaceId == null,
      onPopInvokedWithResult: (pop, _) {
        if (pop) return;
        if (controller.activeSpaceId != null) {
          controller.clearActiveSpace();
          return;
        }
        if (controller.isSearchMode) {
          controller.cancelSearch();
          return;
        }
      },
      child: SwipeRevealRail(
        swipeToReveal:
            !PantheonThemes.isColumnMode(context) &&
            !AppSettings.alwaysShowNavigationRail.value,
        rail: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: Theme.of(context).colorScheme.surface,
              child: AnimatedSize(
                duration: PantheonThemes.animationDuration,
                curve: PantheonThemes.animationCurve,
                child: SpacesNavigationRail(
                  key: ValueKey(Matrix.of(context).client.userID),
                  activeSpaceId: controller.activeSpaceId,
                  unreadSelected:
                      controller.activeFilter == ActiveFilter.unread,
                  onGoToChats: controller.showAllChats,
                  onGoToUnread: controller.showUnreadChats,
                  onGoToSpaceId: controller.setActiveSpace,
                ),
              ),
            ),
            if (PantheonThemes.isColumnMode(context))
              Container(width: 1, color: Theme.of(context).dividerColor),
          ],
        ),
        child: GestureDetector(
          onTap: FocusManager.instance.primaryFocus?.unfocus,
          excludeFromSemantics: true,
          behavior: HitTestBehavior.translucent,
          child: Builder(
            builder: (context) {
              final reveal = SwipeRevealRail.revealOf(context);
              final colorScheme = Theme.of(context).colorScheme;
              return AnimatedBuilder(
                animation: reveal,
                builder: (context, body) => Scaffold(
                  backgroundColor: oneColumnSpacesMode
                      ? Color.lerp(
                          colorScheme.surface,
                          colorScheme.surfaceContainer,
                          reveal.value,
                        )
                      : null,
                  body: SafeArea(
                    top: oneColumnSpacesMode,
                    bottom: false,
                    left: false,
                    right: false,
                    child: Material(
                      clipBehavior: oneColumnSpacesMode
                          ? Clip.hardEdge
                          : Clip.none,
                      borderRadius: oneColumnSpacesMode
                          ? BorderRadius.only(
                              topLeft: Radius.circular(
                                AppConfig.borderRadius * reveal.value,
                              ),
                            )
                          : null,
                      color: oneColumnSpacesMode ? colorScheme.surface : null,
                      child: body,
                    ),
                  ),
                  bottomNavigationBar:
                      AppSettings.chatListSearchAtBottom.value &&
                          controller.activeSpaceId == null
                      ? ChatListBottomSearchBar(controller: controller)
                      : null,
                  floatingActionButton:
                      !controller.isSearchMode &&
                          controller.activeSpaceId == null &&
                          !PantheonThemes.isColumnMode(context)
                      ? ValueListenableBuilder(
                          valueListenable: controller.scrolledToTop,
                          builder: (context, scrolledToTop, _) => StartChatFab(
                            extended:
                                scrolledToTop &&
                                !AppSettings.displayNavigationRail.value,
                          ),
                        )
                      : const SizedBox.shrink(),
                ),
                child: ChatListViewBody(controller),
              );
            },
          ),
        ),
      ),
    );
  }
}
