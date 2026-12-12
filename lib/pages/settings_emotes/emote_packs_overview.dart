import 'package:go_router/go_router.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/emote_pack_list.dart';
import 'package:hermes/widgets/avatar.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:hermes/widgets/layouts/max_width_body.dart';
import 'package:hermes/widgets/matrix.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';

class EmotePacksOverview extends StatefulWidget {
  const EmotePacksOverview({super.key});

  @override
  State<EmotePacksOverview> createState() => _EmotePacksOverviewState();
}

class _EmotePacksOverviewState extends State<EmotePacksOverview> {
  static const _basePath = '/rooms/settings/chat/emotes';

  Future<void> _update(Future<void> Function() change) async {
    await showFutureLoadingDialog(context: context, future: change);
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final client = Matrix.of(context).client;
    return Scaffold(
      appBar: AppBar(
        title: Text(l10n.customEmojisAndStickers),
        automaticallyImplyLeading: !PantheonThemes.isColumnMode(context),
        centerTitle: PantheonThemes.isColumnMode(context),
      ),
      body: MaxWidthBody(
        child: StreamBuilder(
          stream: client.onSync.stream,
          builder: (context, _) {
            final userPack = BasicEvent.fromJson(
              (client.accountData['im.ponies.user_emotes'] ??
                      BasicEvent(type: 'm.dummy', content: {}))
                  .toJson(),
            ).parsedImagePackContent;
            final enabled = enabledEmotePacks(client);
            final packs =
                [
                  for (final ref in listedEmotePacks(client))
                    _PackInfo(client, ref, enabled.contains(ref)),
                ]..sort(
                  (a, b) =>
                      a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                );
            return Column(
              crossAxisAlignment: .stretch,
              children: [
                ListTile(
                  leading: const CircleAvatar(
                    child: Icon(Icons.emoji_emotions_outlined),
                  ),
                  title: Text(l10n.myEmotePack),
                  subtitle: Text(
                    l10n.emotePackImageCount(userPack.images.length),
                  ),
                  trailing: const Icon(Icons.chevron_right_outlined),
                  onTap: () => context.go('$_basePath/mine'),
                ),
                const Divider(),
                ListTile(
                  title: Text(
                    l10n.roomEmotePacks,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.secondary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (packs.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Text(l10n.roomEmotePacksEmpty),
                  ),
                for (final pack in packs)
                  _PackTile(
                    key: ValueKey(pack.ref),
                    pack: pack,
                    onUpdate: _update,
                    onOpen: () => context.go(
                      Uri(
                        path: '$_basePath/pack',
                        queryParameters: {
                          'room': pack.ref.roomId,
                          'key': pack.ref.stateKey,
                        },
                      ).toString(),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}

enum _PackAction { openChat, remove }

class _PackInfo {
  _PackInfo(this.client, this.ref, this.enabled)
    : room = client.getRoomById(ref.roomId) {
    final event = room?.getState('im.ponies.room_emotes', ref.stateKey);
    content = event == null
        ? null
        : BasicEvent.fromJson(event.toJson()).parsedImagePackContent;
  }

  final Client client;
  final EmotePackRef ref;
  final bool enabled;
  final Room? room;
  late final ImagePackContent? content;

  String get name =>
      content?.pack.displayName ??
      room?.getLocalizedDisplayname() ??
      ref.roomId;
}

class _PackTile extends StatelessWidget {
  const _PackTile({
    required this.pack,
    required this.onOpen,
    required this.onUpdate,
    super.key,
  });

  final _PackInfo pack;
  final VoidCallback onOpen;
  final Future<void> Function(Future<void> Function()) onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = L10n.of(context);
    final room = pack.room;
    final content = pack.content;
    final roomName = room?.getLocalizedDisplayname();
    return ListTile(
      leading: Avatar(
        mxContent: content?.pack.avatarUrl ?? room?.avatar,
        name: pack.name,
        client: pack.client,
      ),
      title: Text(pack.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        room == null || content == null
            ? l10n.youAreNoLongerParticipatingInThisChat
            : [
                if (roomName != pack.name) roomName,
                l10n.emotePackImageCount(content.images.length),
              ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      onTap: room == null || content == null ? null : onOpen,
      trailing: Row(
        mainAxisSize: .min,
        children: [
          Switch.adaptive(
            value: pack.enabled,
            onChanged: (enabled) => onUpdate(
              () => setEmotePackEnabled(pack.client, pack.ref, enabled),
            ),
          ),
          PopupMenuButton<_PackAction>(
            onSelected: (action) => switch (action) {
              _PackAction.openChat => context.go(
                room?.isSpace == true
                    ? '/rooms?spaceId=${pack.ref.roomId}'
                    : '/rooms/${pack.ref.roomId}',
              ),
              _PackAction.remove => onUpdate(
                () => forgetEmotePack(pack.client, pack.ref),
              ),
            },
            itemBuilder: (context) => [
              if (room?.membership == Membership.join)
                PopupMenuItem(
                  value: _PackAction.openChat,
                  child: Text(room!.isSpace ? l10n.openSpace : l10n.openChat),
                ),
              PopupMenuItem(
                value: _PackAction.remove,
                child: Text(l10n.removeFromList),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
