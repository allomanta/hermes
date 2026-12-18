// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:convert';

import 'package:async/async.dart';
import 'package:flutter/foundation.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:http/http.dart' as http;
import 'package:managed_configurations/managed_configurations.dart';
import 'package:matrix/matrix_api_lite/utils/logs.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum AppSettings<T> {
  textMessageMaxLength<int>('textMessageMaxLength', 16384),

  /// Max lines for unselected HTML/text bubbles; 0 = unlimited (no fade).
  messagePreviewMaxLines<int>('chat.pantheon.message_preview_max_lines', 50),
  audioRecordingNumChannels<int>('audioRecordingNumChannels', 1),
  audioRecordingAutoGain<bool>('audioRecordingAutoGain', true),
  audioRecordingEchoCancel<bool>('audioRecordingEchoCancel', false),
  audioRecordingNoiseSuppress<bool>('audioRecordingNoiseSuppress', true),
  audioRecordingBitRate<int>('audioRecordingBitRate', 64000),
  audioRecordingSamplingRate<int>('audioRecordingSamplingRate', 48000),
  showNoGoogle<bool>('chat.pantheon.show_no_google', false),
  unifiedPushRegistered<bool>('chat.pantheon.unifiedpush.registered', false),
  unifiedPushEndpoint<String>('chat.pantheon.unifiedpush.endpoint', ''),
  pushNotificationsGatewayUrl<String>(
    'pushNotificationsGatewayUrl',
    'https://push.lageveen.co/_matrix/push/v1/notify',
  ),
  pushNotificationsPusherFormat<String>(
    'pushNotificationsPusherFormat',
    'event_id_only',
  ),
  renderHtml<bool>('chat.pantheon.renderHtml', true),
  fontSizeFactor<double>('chat.pantheon.font_size_factor', 1.0),
  useSystemFont<bool>('chat.pantheon.use_system_font', false),

  /// Font family for the whole app; empty = platform default.
  fontFamily<String>('chat.pantheon.font_family', ''),
  useSystemMonospaceFont<bool>(
    'chat.pantheon.use_system_monospace_font',
    false,
  ),

  /// Font family for code and other monospace text; empty = RobotoMono.
  monospaceFontFamily<String>('chat.pantheon.monospace_font_family', ''),
  interfaceScale<double>('chat.pantheon.interface_scale', 1.0),
  hideRedactedEvents<bool>('chat.pantheon.hideRedactedEvents', true),
  hideUnknownEvents<bool>('chat.pantheon.hideUnknownEvents', true),
  autoplayImages<bool>('chat.pantheon.autoplay_images', true),
  sendTypingNotifications<bool>(
    'chat.pantheon.send_typing_notifications',
    true,
  ),
  sendPublicReadReceipts<bool>('chat.pantheon.send_public_read_receipts', true),
  swipeRightToLeftToReply<bool>('chat.pantheon.swipeRightToLeftToReply', true),
  swipePopEnableFullScreenDrag<bool>(
    'chat.pantheon.swipePopEnableFullScreenDrag',
    true,
  ),
  swipePopDuration<int>('chat.pantheon.swipePopDuration', 280),
  swipePopMinimumDragFraction<double>(
    'chat.pantheon.swipePopMinimumDragFraction',
    0.3,
  ),
  swipePopVelocityThreshold<double>(
    'chat.pantheon.swipePopVelocityThreshold',
    350.0,
  ),

  sendOnEnter<bool>('chat.pantheon.send_on_enter', false),
  sendLoneEmoteAsSticker<bool>(
    'chat.pantheon.send_lone_emote_as_sticker',
    false,
  ),
  displayNavigationRail<bool>('chat.pantheon.display_navigation_rail', false),
  alwaysShowNavigationRail<bool>(
    'chat.pantheon.always_show_navigation_rail',
    true,
  ),
  chatListSearchAtBottom<bool>(
    'chat.pantheon.chat_list_search_at_bottom',
    false,
  ),
  shareKeysWith<String>('chat.pantheon.share_keys_with_2', 'all'),
  noEncryptionWarningShown<bool>(
    'chat.pantheon.no_encryption_warning_shown',
    false,
  ),
  displayChatDetailsColumn('chat.pantheon.display_chat_details_column', false),
  // AppConfig-mirrored settings
  applicationName<String>('chat.pantheon.application_name', 'Hermes'),
  defaultHomeserver<String>('chat.pantheon.default_homeserver', 'matrix.org'),
  // colorSchemeSeed stored as ARGB int
  colorSchemeSeedInt<int>('chat.pantheon.color_scheme_seed', 0xFF5625BA),
  emojiSuggestionLocale<String>('emoji_suggestion_locale', ''),
  openStickersByDefault<bool>('chat.pantheon.open_stickers_by_default', false),
  enableSoftLogout<bool>('chat.pantheon.enable_soft_logout', false),
  enableMatrixNativeOIDC<bool>('chat.pantheon.enable_matrix_native_oidc', true),
  presetHomeserver<String>('chat.pantheon.preset_homeserver', ''),
  welcomeText<String>('chat.pantheon.welcome_text', ''),
  website<String>('chat.pantheon.website_url', 'https://hermes.im'),
  logoUrl<String>(
    'chat.pantheon.logo_url',
    'https://hermes.im/assets/favicon.png',
  ),
  privacyPolicy<String>(
    'chat.pantheon.privacy_policy_url',
    'https://hermes.im/privacy',
  ),
  tos<String>('chat.pantheon.tos_url', 'https://hermes.im/tos'),
  sendTimelineEventTimeout<int>(
    'chat.pantheon.send_timeline_event_timeout',
    15,
  ),
  webNotificationSound<bool>('chat.pantheon.web_notification_sound', true),
  chatFilter<String>('chat.pantheon.chat_filter', 'allChats'),
  hideRoomsInSpaces<bool>('chat.pantheon.hideRoomsInSpaces', false),
  showThumbnailsInTimeline<bool>(
    'chat.pantheon.showThumbnailsInTimeline',
    true,
  ),
  doubleTapToReact<bool>('chat.pantheon.double_tap_to_react', false),
  doubleTapReaction<String>('chat.pantheon.double_tap_reaction', '❤️'),
  benchmarksInLogs<bool>('chat.pantheon.benchmarks_in_logs', false),
  autoSendErrorReports<bool?>('chat.pantheon.auto_send_error_reports', null),
  knownErrorHashes<List<String>>('chat.pantheon.known_crash_hashes', []),
  checkForUpdates<bool>('chat.pantheon.check_for_updates', true),
  lastUpdateCheckDate<String>('chat.pantheon.last_update_check_date', ''),
  customLiveKitInstance<String>('chat.pantheon.custom_live_kit_instance', ''),
  fallbackLiveKitInstance<String>(
    'chat.pantheon.fallback_live_kit_instance',
    '',
  ),
  roomCreationMaxInvite<int>('chat.pantheon.room_creation_max_invite', 10);

  final String key;
  final T _defaultValue;

  const AppSettings(this.key, this._defaultValue);

  static SharedPreferences get store => _store!;
  static SharedPreferences? _store;

  static final changes = ValueNotifier(0);

  static Future<void> _saved(Future<bool> write) async {
    await write;
    changes.value++;
  }

  static Map<String, Object?>? _platformConfiguration;

  T get defaultValue {
    final platformConfig = _platformConfiguration?[name];
    if (platformConfig is T) return platformConfig;
    return _defaultValue;
  }

  static Future<void> reset({bool loadWebConfigFile = true}) async {
    for (final setting in AppSettings.values) {
      await AppSettings.store.remove(setting.key);
    }
    await init(loadWebConfigFile: loadWebConfigFile);
  }

  static Future<SharedPreferences> init({bool loadWebConfigFile = true}) async {
    if (AppSettings._store != null) return AppSettings.store;

    final store = AppSettings._store = await SharedPreferences.getInstance();

    // Migrate wrong datatype for fontSizeFactor
    final fontSizeFactorString = Result(
      () => store.getString(AppSettings.fontSizeFactor.key),
    ).asValue?.value;
    if (fontSizeFactorString != null) {
      Logs().i('Migrate wrong datatype for fontSizeFactor!');
      await store.remove(AppSettings.fontSizeFactor.key);
      final fontSizeFactor = double.tryParse(fontSizeFactorString);
      if (fontSizeFactor != null) {
        await store.setDouble(AppSettings.fontSizeFactor.key, fontSizeFactor);
      }
    }

    if (store.getBool(AppSettings.sendOnEnter.key) == null) {
      await store.setBool(AppSettings.sendOnEnter.key, !PlatformInfos.isMobile);
    }
    if (store.getBool(AppSettings.doubleTapToReact.key) == null) {
      await store.setBool(
        AppSettings.doubleTapToReact.key,
        PlatformInfos.isMobile,
      );
    }

    // Load configuration from config.json file or MDM:
    if (PlatformInfos.isMobile) {
      _platformConfiguration =
          await ManagedConfigurations().getManagedConfigurations;
    } else if (kIsWeb && loadWebConfigFile) {
      try {
        final configJsonString = utf8.decode(
          (await http.get(Uri.parse('config.json'))).bodyBytes,
        );
        _platformConfiguration =
            json.decode(configJsonString) as Map<String, Object?>;
      } on FormatException catch (_) {
        Logs().v('[ConfigLoader] config.json not found');
      } catch (e) {
        Logs().v('[ConfigLoader] config.json not found', e);
      }
    }

    return store;
  }
}

extension AppSettingsBoolNExtension on AppSettings<bool?> {
  bool? get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value;
  }

  Future<void> setItem(bool value) =>
      AppSettings._saved(AppSettings.store.setBool(key, value));
}

extension AppSettingsBoolExtension on AppSettings<bool> {
  bool get value {
    final value = Result(() => AppSettings.store.getBool(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(bool value) =>
      AppSettings._saved(AppSettings.store.setBool(key, value));
}

extension AppSettingsStringExtension on AppSettings<String> {
  String get value {
    final value = Result(() => AppSettings.store.getString(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(String value) =>
      AppSettings._saved(AppSettings.store.setString(key, value));
}

extension AppSettingsIntExtension on AppSettings<int> {
  int get value {
    final value = Result(() => AppSettings.store.getInt(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(int value) =>
      AppSettings._saved(AppSettings.store.setInt(key, value));
}

extension AppSettingsDoubleExtension on AppSettings<double> {
  double get value {
    final value = Result(() => AppSettings.store.getDouble(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(double value) =>
      AppSettings._saved(AppSettings.store.setDouble(key, value));
}

extension AppSettingsStringListExtension on AppSettings<List<String>> {
  List<String> get value {
    final value = Result(() => AppSettings.store.getStringList(key));
    final error = value.asError;
    if (error != null) {
      Logs().e(
        'Unable to fetch $key from storage. Removing entry...',
        error.error,
        error.stackTrace,
      );
    }
    return value.asValue?.value ?? defaultValue;
  }

  Future<void> setItem(List<String> value) =>
      AppSettings._saved(AppSettings.store.setStringList(key, value));
}
