import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'package:hermes/config/app_config.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/mxc_image_cache.dart';
import 'package:hermes/utils/ordered_image_packs.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/sticker_names.dart';
import 'package:hermes/utils/url_launcher.dart';
import 'package:hermes/widgets/mxc_image.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

import '../../widgets/avatar.dart';

class _CloseStickerPickerIntent extends Intent {
  const _CloseStickerPickerIntent();
}

class StickerPickerDialog extends StatefulWidget {
  final Room room;
  final ImagePackUsage usage;
  final void Function(ImagePackImageContent) onSelected;
  final VoidCallback? onEscape;

  const StickerPickerDialog({
    required this.onSelected,
    required this.room,
    this.usage = ImagePackUsage.sticker,
    this.onEscape,
    super.key,
  });

  @override
  StickerPickerDialogState createState() => StickerPickerDialogState();
}

class StickerPickerDialogState extends State<StickerPickerDialog> {
  String? searchFilter;
  late final FocusNode _searchFocusNode = FocusNode();
  final _searchController = TextEditingController();
  final _scrollController = ScrollController();
  static final _imageCache = MxcImageCache(maxEntries: 1024);
  final _packKeys = <String, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    if (PlatformInfos.isDesktop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          _searchFocusNode.requestFocus();
        }
      });
    }
  }

  @override
  void dispose() {
    _searchFocusNode.dispose();
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _handleStickerSelected(ImagePackImageContent image) {
    if (PlatformInfos.isMobile) {
      FocusScope.of(context).unfocus();
    }
    widget.onSelected(image);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final stickerPacks = orderedImagePacks(widget.room, widget.usage);
    final packSlugs = stickerPacks.keys.toList();
    final appBarHeight = packSlugs.isEmpty
        ? kToolbarHeight * 0.8
        : kToolbarHeight * 1.6;
    _packKeys.removeWhere((slug, _) => !stickerPacks.containsKey(slug));

    // ignore: prefer_function_declarations_over_variables
    final packBuilder = (BuildContext context, int packIndex) {
      final pack = stickerPacks[packSlugs[packIndex]]!;
      var filteredImagePackImageEntried = pack.images.entries.toList();
      final searchEmoji = searchFilter?.trim().characters;
      if (searchEmoji?.length == 1 &&
          emojiMatchKey(searchEmoji!.single) != null) {
        final matches = [
          for (final entry in filteredImagePackImageEntried)
            (
              match:
                  entry.key.contains(searchEmoji.single) ||
                      (entry.value.body?.contains(searchEmoji.single) ?? false)
                  ? 2
                  : stickerEmojiMatch(
                      searchEmoji.single,
                      stickerEmojis(entry.value.body),
                    ),
              entry: entry,
            ),
        ].where((match) => match.match > 0).toList();
        mergeSort(matches, compare: (a, b) => b.match.compareTo(a.match));
        filteredImagePackImageEntried = [
          for (final match in matches) match.entry,
        ];
      } else if (searchFilter?.isNotEmpty ?? false) {
        filteredImagePackImageEntried.removeWhere(
          (e) =>
              !(e.key.toLowerCase().contains(searchFilter!.toLowerCase()) ||
                  (e.value.body?.toLowerCase().contains(
                        searchFilter!.toLowerCase(),
                      ) ??
                      false)),
        );
      }
      final imageKeys = filteredImagePackImageEntried
          .map((e) => e.key)
          .toList();
      if (imageKeys.isEmpty) {
        return const SliverToBoxAdapter();
      }
      final packName = pack.pack.displayName ?? packSlugs[packIndex];
      return SliverLayoutBuilder(
        builder: (context, packConstraints) => SliverMainAxisGroup(
          slivers: <Widget>[
            SliverToBoxAdapter(
              child: Column(
                key: _packKeys.putIfAbsent(packSlugs[packIndex], GlobalKey.new),
                children: [
                  if (packName != 'user')
                    ListTile(
                      leading: Avatar(
                        mxContent:
                            pack.pack.avatarUrl ??
                            pack.images.values.firstOrNull?.url,
                        name: packName,
                        client: widget.room.client,
                        size: 36,
                      ),
                      title: Text(packName),
                    ),
                ],
              ),
            ),
            SliverGrid.builder(
              itemCount: imageKeys.length,
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 84,
                mainAxisSpacing: 8.0,
                crossAxisSpacing: 8.0,
              ),
              itemBuilder: (BuildContext context, int imageIndex) {
                final image = pack.images[imageKeys[imageIndex]]!;
                return Tooltip(
                  message: image.body ?? imageKeys[imageIndex],
                  child: InkWell(
                    radius: AppConfig.borderRadius,
                    key: ValueKey(image.url.toString()),
                    onTap: () {
                      // copy the image
                      final imageCopy = ImagePackImageContent.fromJson(
                        image.toJson().copy(),
                      );
                      // set the body, if it doesn't exist, to the key
                      imageCopy.body ??= imageKeys[imageIndex];
                      _handleStickerSelected(imageCopy);
                    },
                    child: AbsorbPointer(
                      absorbing: true,
                      child: MxcImage(
                        client: widget.room.client,
                        memoryCache: _imageCache,
                        uri: image.url,
                        fit: BoxFit.contain,
                        width: 84,
                        height: 84,
                        animated: true,
                        decodeAtDisplaySize: true,
                        isThumbnail: false,
                      ),
                    ),
                  ),
                );
              },
            ),
            SliverLayoutBuilder(
              builder: (context, endConstraints) => SliverToBoxAdapter(
                child: SizedBox(
                  // Leave enough space for a short final pack to reach search.
                  height:
                      packIndex == packSlugs.length - 1 &&
                          !(searchFilter?.isNotEmpty ?? false)
                      ? (packConstraints.viewportMainAxisExtent -
                                appBarHeight -
                                (endConstraints.precedingScrollExtent -
                                    packConstraints.precedingScrollExtent))
                            .clamp(0.0, double.infinity)
                      : packIndex != packSlugs.length - 1
                      ? 20
                      : 0,
                ),
              ),
            ),
          ],
        ),
      );
    };

    return Shortcuts(
      shortcuts: <LogicalKeySet, Intent>{
        LogicalKeySet(LogicalKeyboardKey.escape):
            const _CloseStickerPickerIntent(),
      },
      child: Actions(
        actions: <Type, Action<Intent>>{
          _CloseStickerPickerIntent: CallbackAction<_CloseStickerPickerIntent>(
            onInvoke: (intent) {
              widget.onEscape?.call();
              return null;
            },
          ),
        },
        child: Scaffold(
          backgroundColor: theme.colorScheme.onInverseSurface,
          body: SizedBox(
            width: double.maxFinite,
            child: CustomScrollView(
              controller: _scrollController,
              slivers: <Widget>[
                SliverAppBar(
                  primary: false,
                  floating: true,
                  pinned: true,
                  scrolledUnderElevation: 0,
                  automaticallyImplyLeading: false,
                  backgroundColor: theme.colorScheme.onInverseSurface,
                  toolbarHeight: appBarHeight,
                  title: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (packSlugs.isNotEmpty)
                        SizedBox(
                          height: kToolbarHeight,
                          child: ScrollConfiguration(
                            behavior: ScrollConfiguration.of(context).copyWith(
                              dragDevices: {
                                ...ScrollConfiguration.of(context).dragDevices,
                                PointerDeviceKind.mouse,
                              },
                            ),
                            child: ListView.builder(
                              scrollDirection: Axis.horizontal,
                              itemCount: packSlugs.length,
                              itemBuilder: (context, index) {
                                final pack = stickerPacks[packSlugs[index]]!;
                                final packName =
                                    pack.pack.displayName ?? packSlugs[index];
                                return IconButton(
                                  tooltip: packName,
                                  icon: Avatar(
                                    mxContent:
                                        pack.pack.avatarUrl ??
                                        pack.images.values.firstOrNull?.url,
                                    name: packName,
                                    client: widget.room.client,
                                    size: 36,
                                  ),
                                  onPressed: () async {
                                    _searchFocusNode.unfocus();
                                    if (searchFilter?.isNotEmpty ?? false) {
                                      _searchController.clear();
                                      setState(() => searchFilter = null);
                                      await WidgetsBinding.instance.endOfFrame;
                                      if (!mounted) return;
                                    }
                                    final packContext =
                                        _packKeys[packSlugs[index]]
                                            ?.currentContext;
                                    if (packContext != null &&
                                        packContext.mounted) {
                                      await Scrollable.ensureVisible(
                                        packContext,
                                        duration: const Duration(
                                          milliseconds: 250,
                                        ),
                                        curve: Curves.ease,
                                      );
                                    }
                                  },
                                );
                              },
                            ),
                          ),
                        ),
                      SizedBox(
                        height: 32,
                        child: TextField(
                          controller: _searchController,
                          autofocus: false,
                          focusNode: _searchFocusNode,
                          decoration: InputDecoration(
                            filled: true,
                            fillColor: theme.colorScheme.secondaryContainer,
                            border: OutlineInputBorder(
                              borderSide: BorderSide.none,
                              borderRadius: BorderRadius.circular(99),
                            ),
                            hintText: L10n.of(context).search,
                            hintStyle: TextStyle(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.normal,
                            ),
                            floatingLabelBehavior: FloatingLabelBehavior.never,
                            prefixIcon: const Icon(Icons.search_outlined),
                            contentPadding: EdgeInsets.zero,
                          ),
                          onChanged: (s) => setState(() => searchFilter = s),
                        ),
                      ),
                    ],
                  ),
                ),
                if (packSlugs.isEmpty)
                  SliverFillRemaining(
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(L10n.of(context).noEmotesFound),
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            onPressed: () => UrlLauncher(
                              context,
                              'https://matrix.to/#/#hermes-stickers:janian.de',
                            ).launchUrl(),
                            icon: const Icon(Icons.explore_outlined),
                            label: Text(L10n.of(context).discover),
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  for (var index = 0; index < packSlugs.length; index++)
                    packBuilder(context, index),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
