// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:hermes/utils/android_share_shortcuts.dart';
import 'package:matrix/matrix.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

class AndroidIncomingShare {
  final String id;
  final List<SharedMediaFile> files;
  final ({String clientName, String roomId})? target;
  final String? error;

  AndroidIncomingShare.fromMap(Map value)
    : id = value['id'] as String,
      files = (value['files'] as List)
          .map(
            (file) =>
                SharedMediaFile.fromMap(Map<String, dynamic>.from(file as Map)),
          )
          .toList(),
      target = AndroidShareShortcuts.parseShortcut(
        value['shortcutId'] as String?,
      ),
      error = value['error'] as String?;
}

typedef AndroidShareHandler = Future<bool> Function(AndroidIncomingShare share);

abstract class AndroidIncomingShares {
  static const _channel = MethodChannel('im.hermes.hermes/incoming_shares');
  static const _timeout = Duration(seconds: 10);
  static AndroidShareHandler? _handler;
  static bool _draining = false;
  static bool _dirty = false;

  static void attach(AndroidShareHandler handler) {
    _handler = handler;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'sharesChanged') unawaited(drain());
    });
    unawaited(drain());
  }

  static void detach(AndroidShareHandler handler) {
    if (_handler == handler) _handler = null;
  }

  static Future<void> drain() async {
    final lifecycleState = WidgetsBinding.instance.lifecycleState;
    if (lifecycleState != null && lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _dirty = true;
    if (_draining) return;
    _draining = true;
    try {
      while (_dirty && _handler != null) {
        _dirty = false;
        final values =
            await _channel
                .invokeListMethod<dynamic>('getPendingShares')
                .timeout(_timeout) ??
            [];
        for (final value in values) {
          final handler = _handler;
          if (handler == null) break;
          final share = AndroidIncomingShare.fromMap(value as Map);
          if (await handler(share)) {
            await _channel
                .invokeMethod<void>('completeShare', share.id)
                .timeout(_timeout);
          }
        }
      }
    } catch (e, s) {
      Logs().w('Unable to receive Android share', e, s);
    } finally {
      _draining = false;
    }
  }
}
