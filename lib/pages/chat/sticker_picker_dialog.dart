import 'dart:math';

import 'package:collection/collection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';

import 'package:hermes/config/app_config.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/localized_exception_extension.dart';
import 'package:hermes/utils/mxc_image_cache.dart';
import 'package:hermes/utils/ordered_image_packs.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/position_from_build_context.dart';
import 'package:hermes/utils/sticker_history.dart';
import 'package:hermes/utils/sticker_search.dart';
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

  ImagePackImageContent _withBody(ImagePackImageContent image, String name) =>
      ImagePackImageContent.fromJson(image.toJson().copy())..body ??= name;

  Future<void> _showStickerMenu(
    BuildContext context,
    ImagePackImageContent image,
    Offset? at,
  ) async {
    final l10n = L10n.of(context);
    final client = widget.room.client;
    final favorite = isFavoriteSticker(client, image.url);
    final toggle = await showMenu<bool>(
      context: context,
      position: at == null ? context.position : context.positionAt(at),
      items: [
        PopupMenuItem(
          value: true,
          child: Row(
            mainAxisSize: .min,
            spacing: 12,
            children: [
              Icon(favorite ? Icons.star : Icons.star_outline),
              Flexible(
                child: Text(
                  favorite ? l10n.removeFromFavorites : l10n.addToFavorites,
                ),
              ),
            ],
          ),
        ),
      ],
    );
    if (toggle != true || !mounted) return;
    final saved = setFavoriteSticker(client, image, !favorite);
    setState(() {});
    try {
      await saved;
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(this.context).showSnackBar(
        SnackBar(content: Text(e.toLocalizedString(this.context))),
      );
    }
  }

  Widget _stickerTile(ImagePackImageContent image, String name, Key key) =>
      Tooltip(
        message: image.body ?? name,
        child: Builder(
          builder: (tileContext) => InkWell(
            radius: AppConfig.borderRadius,
            key: key,
            onTap: () => _handleStickerSelected(_withBody(image, name)),
            onLongPress: widget.usage == ImagePackUsage.sticker
                ? () => _showStickerMenu(
                    tileContext,
                    _withBody(image, name),
                    null,
                  )
                : null,
            onSecondaryTapUp: widget.usage == ImagePackUsage.sticker
                ? (details) => _showStickerMenu(
                    tileContext,
                    _withBody(image, name),
                    details.globalPosition,
                  )
                : null,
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
        ),
      );

  Widget _section(
    String title,
    IconData icon,
    List<ImagePackImageContent> stickers,
    String keyPrefix, {
    int? maxRows,
  }) => SliverLayoutBuilder(
    builder: (context, constraints) {
      final columns = max(1, (constraints.crossAxisExtent / (84 + 8)).ceil());
      final shown = stickers
          .take(maxRows == null ? stickers.length : maxRows * columns)
          .toList();
      return SliverMainAxisGroup(
        slivers: [
          SliverToBoxAdapter(
            child: ListTile(leading: Icon(icon), title: Text(title)),
          ),
          SliverGrid.builder(
            itemCount: shown.length,
            gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: 84,
              mainAxisSpacing: 8.0,
              crossAxisSpacing: 8.0,
            ),
            itemBuilder: (context, i) => _stickerTile(
              shown[i],
              shown[i].body ?? '',
              ValueKey('$keyPrefix ${shown[i].url}'),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 20)),
        ],
      );
    },
  );

  Widget _searchResults(
    Map<String, ImagePackContent> packs,
    List<String> terms,
  ) {
    final urls = <Uri>{};
    final matches = [
      for (final pack in packs.values)
        for (final image in pack.images.entries)
          if (urls.add(image.value.url))
            (
              score: stickerSearchScore(terms, image.key, image.value.body),
              image: image,
            ),
    ].where((match) => match.score > 0).toList();
    mergeSort(matches, compare: (a, b) => b.score.compareTo(a.score));
    return SliverGrid.builder(
      itemCount: matches.length,
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 84,
        mainAxisSpacing: 8.0,
        crossAxisSpacing: 8.0,
      ),
      itemBuilder: (context, i) => _stickerTile(
        matches[i].image.value,
        matches[i].image.key,
        ValueKey(matches[i].image.value.url.toString()),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = L10n.of(context);
    final showHistory =
        widget.usage == ImagePackUsage.sticker &&
        !(searchFilter?.isNotEmpty ?? false);
    final favorites = showHistory
        ? favoriteStickers(widget.room.client)
        : const <ImagePackImageContent>[];
    final recents = showHistory
        ? recentStickers(widget.room.client)
              .where((recent) => !favorites.any((f) => f.url == recent.url))
              .toList()
        : const <ImagePackImageContent>[];

    final stickerPacks = orderedImagePacks(widget.room, widget.usage);
    final packSlugs = stickerPacks.keys.toList();
    final appBarHeight = packSlugs.isEmpty
        ? kToolbarHeight * 0.8
        : kToolbarHeight * 1.6;
    _packKeys.removeWhere((slug, _) => !stickerPacks.containsKey(slug));
    final terms = stickerSearchTerms(searchFilter ?? '');

    // ignore: prefer_function_declarations_over_variables
    final packBuilder = (BuildContext context, int packIndex) {
      final pack = stickerPacks[packSlugs[packIndex]]!;
      final imageKeys = pack.images.keys.toList();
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
              itemBuilder: (BuildContext context, int imageIndex) =>
                  _stickerTile(
                    pack.images[imageKeys[imageIndex]]!,
                    imageKeys[imageIndex],
                    ValueKey(
                      pack.images[imageKeys[imageIndex]]!.url.toString(),
                    ),
                  ),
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
                else ...[
                  if (favorites.isNotEmpty)
                    _section(
                      l10n.favorites,
                      Icons.star_outline,
                      favorites,
                      'favorite',
                    ),
                  if (recents.isNotEmpty)
                    _section(
                      l10n.recentlyUsed,
                      Icons.history_outlined,
                      recents,
                      'recent',
                      maxRows: 2,
                    ),
                  if (terms.isEmpty)
                    for (var index = 0; index < packSlugs.length; index++)
                      packBuilder(context, index)
                  else
                    _searchResults(stickerPacks, terms),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
