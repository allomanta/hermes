import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/pages/chat_list/chat_list.dart';
import 'package:hermes/utils/sync_status_localization.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/matrix.dart';

class ChatListHeader extends StatelessWidget implements PreferredSizeWidget {
  final ChatListController controller;

  const ChatListHeader({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isColumnMode = PantheonThemes.isColumnMode(context);

    return SliverAppBar(
      floating: true,
      toolbarHeight: 72,
      pinned: PantheonThemes.isColumnMode(context),
      scrolledUnderElevation: 0,
      shape: isColumnMode
          ? Border(bottom: BorderSide(color: theme.dividerColor, width: 1))
          : null,
      backgroundColor: isColumnMode
          ? theme.colorScheme.surface.withAlpha(240)
          : Colors.transparent,
      automaticallyImplyLeading: false,
      title: ChatListSearchField(controller: controller),
    );
  }

  @override
  Size get preferredSize => const Size.fromHeight(56);
}

class ChatListSearchField extends StatelessWidget {
  final ChatListController controller;

  const ChatListSearchField({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final client = Matrix.of(context).client;
    return StreamBuilder(
      stream: client.onSyncStatus.stream,
      builder: (context, snapshot) {
        final status =
            client.onSyncStatus.value ??
            const SyncStatusUpdate(SyncStatus.waitingForResponse);
        final hide =
            client.onSync.value != null &&
            status.status != SyncStatus.error &&
            client.prevBatch != null;
        return TextField(
          controller: controller.searchController,
          focusNode: controller.searchFocusNode,
          textInputAction: TextInputAction.search,
          onChanged: controller.onSearchEnter,
          decoration: InputDecoration(
            filled: true,
            fillColor: theme.colorScheme.secondaryContainer,
            border: OutlineInputBorder(
              borderSide: BorderSide.none,
              borderRadius: BorderRadius.circular(99),
            ),
            hintText: hide
                ? L10n.of(context).search
                : status.calcLocalizedString(context),
            hintStyle: TextStyle(
              color: theme.colorScheme.onPrimaryContainer,
              fontWeight: FontWeight.normal,
            ),

            prefixIcon: hide
                ? controller.isSearchMode
                      ? IconButton(
                          tooltip: L10n.of(context).cancel,
                          icon: const Icon(Icons.close_outlined),
                          onPressed: controller.cancelSearch,
                          color: theme.colorScheme.onPrimaryContainer,
                        )
                      : PantheonThemes.isColumnMode(context)
                      ? Icon(
                          Icons.search_outlined,
                          color: theme.colorScheme.onPrimaryContainer,
                        )
                      : IconButton(
                          tooltip: L10n.of(context).alwaysShowNavigationRail,
                          icon: const Icon(Icons.menu),
                          onPressed: controller.toggleNavigationRail,
                          color: theme.colorScheme.onPrimaryContainer,
                        )
                : Container(
                    margin: const EdgeInsets.all(12),
                    width: 8,
                    height: 8,
                    child: Center(
                      child: CircularProgressIndicator.adaptive(
                        strokeWidth: 2,
                        value: status.progress,
                      ),
                    ),
                  ),
          ),
        );
      },
    );
  }
}

class ChatListBottomSearchBar extends StatelessWidget {
  final ChatListController controller;

  const ChatListBottomSearchBar({super.key, required this.controller});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surface,
      shape: PantheonThemes.isColumnMode(context)
          ? Border(top: BorderSide(color: theme.dividerColor, width: 1))
          : null,
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: ChatListSearchField(controller: controller),
          ),
        ),
      ),
    );
  }
}
