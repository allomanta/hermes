import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/utils/client_download_content_extension.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_locals.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AndroidShareShortcuts {
  static const _channel = MethodChannel(
    'im.hermes.hermes/direct_share_shortcuts',
  );
  static const _maxShortcuts = 5;
  static const _historyKey = 'im.hermes.direct_share.recent';
  static const _idPrefix = 'hermes-share:';

  static final Map<String, String> _avatarCache = {};
  static List<Client> _latestClients = [];
  static MatrixLocals? _latestLocals;
  static Future<void>? _publishing;
  static bool _dirty = false;
  static Completer<void> _changed = Completer<void>();
  static String? _lastPublishedSignature;
  static final Set<String> _pendingUsage = {};
  static Set<String> _watchedIds = {};

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static String _shortcutId(Room room) => _idFor(room.client, room.id);

  static String _idFor(Client client, String roomId) =>
      '$_idPrefix${jsonEncode([client.clientName, roomId])}';

  static bool affectsShortcuts(Client client, SyncUpdate update) {
    final rooms = update.rooms;
    if (rooms == null || _watchedIds.isEmpty) return false;
    return [
      ...?rooms.join?.keys,
      ...?rooms.leave?.keys,
    ].any((roomId) => _watchedIds.contains(_idFor(client, roomId)));
  }

  static Completer<void> _invalidatePublication() {
    _changed.complete();
    return _changed = Completer<void>();
  }

  /// Record only a successfully sent share, never opening a preview or receiving
  /// a message. Persist the order so startup does not replace it with sync order.
  static Future<void> recordShare(Room room) async {
    if (!_supported) return;
    try {
      final store = await SharedPreferences.getInstance();
      if (!_latestClients.contains(room.client) || !room.client.isLogged()) {
        return;
      }
      final id = _shortcutId(room);
      final recent = store.getStringList(_historyKey) ?? [];
      recent.remove(id);
      recent.insert(0, id);
      final saved = store.setStringList(
        _historyKey,
        recent.take(_maxShortcuts).toList(),
      );
      _pendingUsage.add(id);
      final changed = _invalidatePublication();
      await saved;
      final locals = _latestLocals;
      if (changed.isCompleted || locals == null) return;
      await schedulePublish(_latestClients, locals);
    } catch (error, stackTrace) {
      debugPrint('Failed to record Android share shortcut: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static Future<void> schedulePublish(
    List<Client> clients,
    MatrixLocals locals,
  ) async {
    if (!_supported) return;
    _latestClients = clients.where((client) => client.isLogged()).toList();
    _latestLocals = locals;
    _invalidatePublication();
    _dirty = true;
    await (_publishing ??= _publishWhileDirty());
  }

  static Future<void> _publishWhileDirty() async {
    try {
      while (_dirty) {
        _dirty = false;
        await _publishCurrentSelection();
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to publish Android share shortcuts: $error');
      debugPrintStack(stackTrace: stackTrace);
    } finally {
      _publishing = null;
    }
  }

  static Future<void> _publishCurrentSelection() async {
    final clients = _latestClients;
    final locals = _latestLocals;
    final changed = _changed;
    if (locals == null) return;

    final store = await SharedPreferences.getInstance();
    await Future.any([
      Future.wait(clients.map((client) async => await client.roomsLoading)),
      changed.future,
    ]);
    if (changed.isCompleted) return;
    final history = store.getStringList(_historyKey) ?? [];
    _watchedIds = history.toSet();
    final rooms = <String, Room>{};
    for (final id in history) {
      final target = parseShortcut(id);
      if (target == null) continue;
      final room = clients
          .firstWhereOrNull(
            (client) =>
                client.clientName == target.clientName && client.isLogged(),
          )
          ?.getRoomById(RoomId(target.roomId));
      if (room != null &&
          room.membership == Membership.join &&
          !room.isSpace &&
          room.canSendDefaultMessages) {
        rooms[id] = room;
      }
      if (rooms.length == _maxShortcuts) break;
    }
    final selected = rooms.keys.toList();
    final shortcuts = await Future.wait(
      selected.map((id) async {
        final room = rooms[id]!;
        final label = room.getLocalizedDisplayname(locals);
        return <String, dynamic>{
          'id': id,
          'shortLabel': label,
          'longLabel': label,
          'action': AppConfig.inviteLinkPrefix + room.id,
          'icon': await _loadAvatar(room, changed),
          'isBot': false,
          'isConversation': true,
        };
      }),
    );
    if (changed.isCompleted) return;

    final signature = jsonEncode([
      for (final shortcut in shortcuts)
        {
          ...shortcut,
          'icon': shortcut['icon'] == null
              ? null
              : rooms[shortcut['id']]!.avatar.toString(),
        },
    ]);
    if (signature != _lastPublishedSignature) {
      // Send empty selections too: native shortcuts survive process restarts.
      final published = await _channel.invokeMethod<bool>(
        'publishShareShortcuts',
        shortcuts,
      );
      if (changed.isCompleted || published != true) return;
      _lastPublishedSignature = signature;
    }
    for (final id in selected.where(_pendingUsage.contains).toList()) {
      await _channel.invokeMethod('reportShareShortcutUsed', id);
      if (changed.isCompleted) return;
      _pendingUsage.remove(id);
    }
    _pendingUsage.retainAll(selected);
  }

  static Future<String?> _loadAvatar(Room room, Completer<void> changed) async {
    final avatar = room.avatar;
    if (avatar == null) return null;
    final cacheKey = jsonEncode([room.client.clientName, avatar.toString()]);
    final cached = _avatarCache.remove(cacheKey);
    if (cached != null) {
      _avatarCache[cacheKey] = cached;
      return cached;
    }
    try {
      final bytes = await room.client
          .downloadMxcCached(
            avatar,
            width: 192,
            height: 192,
            thumbnailMethod: ThumbnailMethod.crop,
            animated: false,
            isThumbnail: true,
            rounded: true,
          )
          .timeout(const Duration(seconds: 3));
      final encoded = base64Encode(bytes);
      if (!changed.isCompleted) {
        _avatarCache[cacheKey] = encoded;
        while (_avatarCache.length > _maxShortcuts) {
          _avatarCache.remove(_avatarCache.keys.first);
        }
      }
      return encoded;
    } catch (error, stackTrace) {
      debugPrint('Failed to load shortcut avatar: $error');
      debugPrintStack(stackTrace: stackTrace);
      // Retry on a later refresh instead of permanently caching a failed fetch.
      return null;
    }
  }

  static Future<void> clear({String? clientName}) async {
    if (!_supported) return;
    final locals = _latestLocals;
    _latestClients = clientName == null
        ? []
        : _latestClients.where((c) => c.clientName != clientName).toList();
    final changed = _invalidatePublication();
    _dirty = false;
    _avatarCache.clear();
    _lastPublishedSignature = null;
    _pendingUsage.clear();
    _watchedIds = {};
    try {
      await _channel.invokeMethod('clearShareShortcuts');
      if (clientName != null) {
        final store = await SharedPreferences.getInstance();
        final prefix = '$_idPrefix[${jsonEncode(clientName)},';
        final recent = store.getStringList(_historyKey) ?? [];
        await store.setStringList(
          _historyKey,
          recent.where((id) => !id.startsWith(prefix)).toList(),
        );
      }
      if (!changed.isCompleted && _latestClients.isNotEmpty && locals != null) {
        await schedulePublish(_latestClients, locals);
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to clear Android share shortcuts: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
  }

  static ({String clientName, String roomId})? parseShortcut(String? id) {
    try {
      if (id == null || !id.startsWith(_idPrefix)) return null;
      final target = jsonDecode(id.substring(_idPrefix.length));
      if (target case [final String clientName, final String roomId]) {
        if (clientName.isNotEmpty && roomId.isNotEmpty) {
          return (clientName: clientName, roomId: roomId);
        }
      }
    } catch (error, stackTrace) {
      debugPrint('Failed to parse Direct Share shortcut: $error');
      debugPrintStack(stackTrace: stackTrace);
    }
    return null;
  }
}
