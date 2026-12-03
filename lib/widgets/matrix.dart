// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';
import 'dart:convert';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/android_share_shortcuts.dart';
import 'package:hermes/utils/client_manager.dart';
import 'package:hermes/utils/custom_http_client.dart';
import 'package:hermes/utils/init_with_restore.dart';
import 'package:hermes/utils/matrix_sdk_extensions/matrix_file_extension.dart';
import 'package:hermes/utils/notifications/background_push.dart';
import 'package:hermes/utils/notifications/notification_background_handler.dart';
import 'package:hermes/utils/notifications/push_helper.dart';
import 'package:hermes/utils/notifications/show_local_notification.dart';
import 'package:hermes/utils/platform_infos.dart';
import 'package:hermes/utils/search_index/message_search_index.dart';
import 'package:hermes/utils/search_index/message_search_indexer.dart';
import 'package:hermes/utils/uia_request_manager.dart';
import 'package:hermes/widgets/adaptive_dialogs/show_ok_cancel_alert_dialog.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:hermes/widgets/hermes_app.dart';
import 'package:intl/intl.dart';
import 'package:just_audio/just_audio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/encryption.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:universal_html/html.dart' as html;
import 'package:url_launcher/url_launcher_string.dart';

import '../config/setting_keys.dart';
import '../pages/key_verification/key_verification_dialog.dart';
import '../utils/account_bundles.dart';

class Matrix extends StatefulWidget {
  final Widget? child;

  final List<Client> clients;

  final Map<String, String>? queryParameters;

  final SharedPreferences store;

  const Matrix({
    this.child,
    required this.clients,
    required this.store,
    this.queryParameters,
    super.key,
  });

  @override
  MatrixState createState() => MatrixState();

  /// Returns the (nearest) Client instance of your application.
  static MatrixState of(BuildContext context) =>
      Provider.of<MatrixState>(context, listen: false);
}

class EventJumpRequest {
  final String roomId;
  final String eventId;

  const EventJumpRequest({required this.roomId, required this.eventId});
}

class MatrixState extends State<Matrix> {
  int _activeClient = -1;
  String? activeBundle;
  String? activeSpaceId;
  bool webHasFocus = true;
  StreamSubscription<html.Event>? onFocusSub;
  StreamSubscription<html.Event>? onBlurSub;

  SharedPreferences get store => widget.store;

  BackgroundPush? backgroundPush;

  final ValueNotifier<String?> activeCallRoomId = ValueNotifier(null);
  final ValueNotifier<CallPosition> callPosition = ValueNotifier(
    CallPosition.fullScreen,
  );

  Client get client {
    if (_activeClient < 0 || _activeClient >= widget.clients.length) {
      return currentBundle!.first!;
    }
    return widget.clients[_activeClient];
  }

  bool get isMultiAccount => widget.clients.length > 1;

  int getClientIndexByMatrixId(String matrixId) =>
      widget.clients.indexWhere((client) => client.userID == matrixId);

  void setActiveClient(Client? cl) {
    final i = widget.clients.indexWhere((c) => c == cl);
    if (i != -1) {
      _activeClient = i;
    } else {
      Logs().w('Tried to set an unknown client ${cl!.userID} as active');
    }
  }

  List<Client?>? get currentBundle {
    if (!hasComplexBundles) {
      return List.from(widget.clients);
    }
    final bundles = accountBundles;
    if (bundles.containsKey(activeBundle)) {
      return bundles[activeBundle];
    }
    return bundles.values.first;
  }

  Map<String?, List<Client?>> get accountBundles {
    final resBundles =
        <String?, List<({Client? client, AccountBundle? bundle})>>{};
    for (var i = 0; i < widget.clients.length; i++) {
      final bundles = widget.clients[i].accountBundles;
      for (final bundle in bundles) {
        if (bundle.name == null) {
          continue;
        }
        resBundles[bundle.name] ??= [];
        resBundles[bundle.name]!.add((
          client: widget.clients[i],
          bundle: bundle,
        ));
      }
    }
    for (final b in resBundles.values) {
      b.sort(
        (a, b) => a.bundle!.priority == null
            ? 1
            : b.bundle!.priority == null
            ? -1
            : a.bundle!.priority!.compareTo(b.bundle!.priority!),
      );
    }
    return resBundles.map(
      (k, v) => MapEntry(k, v.map((vv) => vv.client).toList()),
    );
  }

  bool get hasComplexBundles => accountBundles.values.any((v) => v.length > 1);

  Client? _loginClientCandidate;

  AudioPlayer? audioPlayer;
  final ValueNotifier<String?> voiceMessageEventId = ValueNotifier(null);
  final ValueNotifier<EventJumpRequest?> eventJumpRequest = ValueNotifier(null);

  void requestEventJump({required String roomId, required String eventId}) {
    eventJumpRequest.value = EventJumpRequest(roomId: roomId, eventId: eventId);
  }

  void openEventInChat(
    BuildContext context, {
    required String roomId,
    required String eventId,
  }) {
    if (eventId.isEmpty) return;
    context.push(
      '/${Uri(pathSegments: ['rooms', roomId], queryParameters: {'event': eventId})}',
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      requestEventJump(roomId: roomId, eventId: eventId);
    });
  }

  Future<Client> getLoginClient() async {
    if (widget.clients.isNotEmpty && !client.isLogged()) {
      return client;
    }
    final candidate = _loginClientCandidate ??=
        await ClientManager.createClient(
            '${AppSettings.applicationName.value}-${DateTime.now().millisecondsSinceEpoch}',
            store,
          )
          ..onLoginStateChanged.stream
              .where((l) => l == LoginState.loggedIn)
              .first
              .then((_) {
                if (!widget.clients.contains(_loginClientCandidate)) {
                  widget.clients.add(_loginClientCandidate!);
                }
                ClientManager.addClientNameToStore(
                  _loginClientCandidate!.clientName,
                  store,
                );
                _registerSubs(_loginClientCandidate!.clientName);
                setActiveClient(_loginClientCandidate);
                _loginClientCandidate = null;
                HermesApp.router.go('/backup');
              });
    if (widget.clients.isEmpty) widget.clients.add(candidate);
    return candidate;
  }

  Client? getClientByName(String name) =>
      widget.clients.firstWhereOrNull((c) => c.clientName == name);

  final onRoomKeyRequestSub = <String, StreamSubscription>{};
  final onKeyVerificationRequestSub = <String, StreamSubscription>{};
  final onNotification = <String, StreamSubscription>{};
  final onReadNotifications = <String, StreamSubscription<SyncUpdate>>{};
  final searchIndexers = <String, MessageSearchIndexer>{};
  final onLogoutSub = <String, StreamSubscription<LoginState>>{};
  final onUiaRequest = <String, StreamSubscription<UiaRequest>>{};

  String? _cachedPassword;
  Timer? _cachedPasswordClearTimer;

  String? get cachedPassword => _cachedPassword;

  set cachedPassword(String? p) {
    Logs().d('Password cached');
    _cachedPasswordClearTimer?.cancel();
    _cachedPassword = p;
    _cachedPasswordClearTimer = Timer(const Duration(minutes: 10), () {
      _cachedPassword = null;
      Logs().d('Cached Password cleared');
    });
  }

  String? get activeRoomId {
    if (PantheonThemes.isMainColumnVisible(context) &&
        !PantheonThemes.isColumnMode(context)) {
      return null;
    }
    final route = HermesApp.router.routeInformationProvider.value.uri.path;
    if (!route.startsWith('/rooms/')) return null;
    return route.split('/')[2];
  }

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onStateChange: didChangeAppLifecycleState);
    if (PlatformInfos.isDesktop) {
      _desktopSyncWatchdog = Timer.periodic(
        const Duration(minutes: 1),
        (_) => checkDesktopSync(),
      );
    }
    if (kIsWeb) {
      onFocusSub = html.window.onFocus.listen((_) => webHasFocus = true);
      onBlurSub = html.window.onBlur.listen((_) => webHasFocus = false);
    }
    initMatrix();
  }

  AppLifecycleListener? _listener;
  Timer? _desktopSyncWatchdog;
  static const desktopSyncStallTimeout = Duration(minutes: 5);
  final Map<Client, DateTime> _lastDesktopSync = {};
  final Set<Client> _recoveringDesktopSync = {};
  final onSyncStatus = <String, StreamSubscription<SyncStatusUpdate>>{};
  Future<bool?>? _localNotificationsInitialized;
  static bool _handledMacNotificationLaunch = false;
  AppLifecycleState? _lifecycleState;

  Future<void> handleNotificationResponse(NotificationResponse response) async {
    if (!mounted || widget.clients.isEmpty) return;
    await notificationTap(
      response,
      clients: widget.clients,
      router: HermesApp.router,
      l10n: null,
    );
  }

  /// Handles a cold-start click on a macOS notification once the router is
  /// mounted. The plugin does not deliver it via the response callback.
  Future<void> _handleMacNotificationLaunch() async {
    if (!mounted || _handledMacNotificationLaunch) return;
    try {
      final details = await FlutterLocalNotificationsPlugin()
          .getNotificationAppLaunchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp != true || response == null) {
        return;
      }
      // The router must be mounted before handling a cold-start click.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || widget.clients.isEmpty || _handledMacNotificationLaunch) {
        return;
      }
      _handledMacNotificationLaunch = true;
      await handleNotificationResponse(response);
    } catch (e, s) {
      Logs().w('Unable to handle notification launch', e, s);
    }
  }

  void _registerSubs(String name) {
    final c = getClientByName(name);
    if (c == null) {
      Logs().w(
        'Attempted to register subscriptions for non-existing client $name',
      );
      return;
    }
    if (PlatformInfos.isDesktop) {
      _lastDesktopSync.putIfAbsent(c, DateTime.now);
      onSyncStatus[name] ??= c.onSyncStatus.stream.listen((status) {
        if (status.status == SyncStatus.finished) {
          _lastDesktopSync[c] = DateTime.now();
        }
      });
    }
    onRoomKeyRequestSub[name] ??= c.onRoomKeyRequest.stream.listen((
      RoomKeyRequest request,
    ) async {
      if (widget.clients.any(
        ((cl) =>
            cl.userID == request.requestingDevice.userId &&
            cl.identityKey == request.requestingDevice.curve25519Key),
      )) {
        Logs().i(
          '[Key Request] Request is from one of our own clients, forwarding the key...',
        );
        await request.forwardKey();
      }
    });
    onKeyVerificationRequestSub[name] ??= c.onKeyVerificationRequest.stream
        .listen((KeyVerification request) async {
          var hidPopup = false;
          request.onUpdate = () {
            if (!hidPopup &&
                {
                  KeyVerificationState.done,
                  KeyVerificationState.error,
                }.contains(request.state)) {
              HermesApp.router.pop('dialog');
            }
            hidPopup = true;
          };
          request.onUpdate = null;
          hidPopup = true;
          await KeyVerificationDialog(request: request).show(
            HermesApp.router.routerDelegate.navigatorKey.currentContext ??
                context,
          );
        });
    onLogoutSub[name] ??= c.onLoginStateChanged.stream
        .where((state) => state == LoginState.loggedOut)
        .listen((_) {
          unawaited(AndroidShareShortcuts.clear(clientName: c.clientName));
          unawaited(
            searchIndexers.remove(c.clientName)?.dispose(discardPending: true),
          );
          MessageSearchIndex.unregister(c.clientName);
          final loggedInWithMultipleClients = widget.clients.length > 1;

          _cancelSubs(c.clientName);
          widget.clients.remove(c);
          ClientManager.removeClientNameFromStore(c.clientName, store);
          InitWithRestoreExtension.deleteSessionBackup(name);

          if (loggedInWithMultipleClients) {
            final snackbarContext =
                HermesApp.router.routerDelegate.navigatorKey.currentContext ??
                context;

            if (!snackbarContext.mounted) return;
            final l10n = L10n.of(snackbarContext);
            ScaffoldMessenger.of(
              snackbarContext,
            ).showSnackBar(SnackBar(content: Text(l10n.oneClientLoggedOut)));
            return;
          }
          HermesApp.router.go('/');
        });
    onUiaRequest[name] ??= c.onUiaRequest.stream.listen(uiaRequestHandler);
    final searchIndex = MessageSearchIndex.forClient(name);
    if (searchIndex != null) {
      searchIndexers[name] ??= MessageSearchIndexer(c, searchIndex)
        ..indexStoredEvents();
    }
    onReadNotifications[name] ??= c.onSync.stream
        .where((sync) => sync.hasRoomUpdate)
        .listen((_) {
          unawaited(
            clearReadNotifications(
              client: c,
              flutterLocalNotificationsPlugin:
                  FlutterLocalNotificationsPlugin(),
            ),
          );
        });
    if (PlatformInfos.isWeb || PlatformInfos.isDesktop) {
      // Wait for both: the first sync may already be done before the plugin
      // has been initialized.
      Future.wait<Object?>([
            _localNotificationsInitialized ?? Future<bool?>.value(true),
            c.onSync.stream.first,
          ])
          .then((_) {
            if (!mounted || !widget.clients.contains(c)) return;
            if (kIsWeb) {
              WebFlutterLocalNotificationsPlugin()
                  .requestNotificationsPermission();
            }
            onNotification[name] ??= c.onNotification.stream.listen((
              event,
            ) async {
              try {
                await showLocalNotification(
                  event,
                  // ignore: use_build_context_synchronously
                  context: context,
                  // Only the active client's open room is visible.
                  activeRoomId: c == client ? activeRoomId : null,
                  setActiveClient: setActiveClient,
                );
              } catch (e, s) {
                Logs().w('Unable to display local notification', e, s);
              }
            });
          })
          .catchError((Object e, StackTrace s) {
            Logs().w('Unable to initialize local notifications', e, s);
          });
    }
  }

  void _cancelSubs(String name) {
    onSyncStatus.remove(name)?.cancel();
    final client = getClientByName(name);
    if (client != null) _lastDesktopSync.remove(client);
    onRoomKeyRequestSub[name]?.cancel();
    onRoomKeyRequestSub.remove(name);
    onKeyVerificationRequestSub[name]?.cancel();
    onKeyVerificationRequestSub.remove(name);
    onLogoutSub[name]?.cancel();
    onLogoutSub.remove(name);
    onNotification[name]?.cancel();
    onNotification.remove(name);
    onReadNotifications.remove(name)?.cancel();
    unawaited(searchIndexers.remove(name)?.dispose());
  }

  Future<void> initMatrix() async {
    if (PlatformInfos.isMobile) {
      backgroundPush = BackgroundPush(
        this,
        onFcmError: (errorMsg, {Uri? link}) async {
          final context =
              HermesApp.router.routerDelegate.navigatorKey.currentContext ??
              this.context;
          if (!context.mounted) return;
          final result = await showOkCancelAlertDialog(
            context: context,
            title: L10n.of(context).pushNotificationsNotAvailable,
            message: errorMsg,
            okLabel: link == null
                ? L10n.of(context).ok
                : L10n.of(context).learnMore,
            cancelLabel: L10n.of(context).doNotShowAgain,
          );
          if (result == OkCancelResult.ok && link != null) {
            launchUrlString(
              link.toString(),
              mode: LaunchMode.externalApplication,
            );
          }
          if (result == OkCancelResult.cancel) {
            await AppSettings.showNoGoogle.setItem(true);
          }
        },
      );
    }
    if (backgroundPush == null) {
      final initialized = _localNotificationsInitialized =
          FlutterLocalNotificationsPlugin().initialize(
            settings: InitializationSettings(
              linux: LinuxInitializationSettings(
                defaultActionName: HermesNotificationActions.open.name,
              ),
              windows: ClientManager.windowsNotificationSettings,
              macOS: const DarwinInitializationSettings(),
              iOS: const DarwinInitializationSettings(),
              android: const AndroidInitializationSettings(
                'notifications_icon',
              ),
            ),
            onDidReceiveNotificationResponse: handleNotificationResponse,
          );
      if (PlatformInfos.isMacOS) {
        unawaited(
          initialized.then((_) => _handleMacNotificationLaunch()).catchError((
            Object e,
            StackTrace s,
          ) {
            Logs().w('Unable to initialize local notifications', e, s);
          }),
        );
      }
    }

    for (final c in widget.clients) {
      _registerSubs(c.clientName);
    }
  }

  void didChangeAppLifecycleState(AppLifecycleState state) {
    final wasDetached = _lifecycleState == AppLifecycleState.detached;
    _lifecycleState = state;
    if (wasDetached) {
      backgroundPush?.openRoomFromNotification(newActivity: true);
    }
    final foreground = state == AppLifecycleState.resumed;
    for (final client in widget.clients) {
      client.syncPresence = state == AppLifecycleState.resumed
          ? null
          : PresenceType.unavailable;
      if (PlatformInfos.isMobile) {
        client.backgroundSync = foreground;
        client.requestHistoryOnLimitedTimeline = !foreground;
        Logs().v('Set background sync to', foreground);
      }
    }
    if (PlatformInfos.isDesktop && state == AppLifecycleState.resumed) {
      checkDesktopSync();
    }
  }

  @visibleForTesting
  void checkDesktopSync([DateTime? now]) {
    if (!mounted || !PlatformInfos.isDesktop) return;
    final currentTime = now ?? DateTime.now();
    for (final client in widget.clients) {
      if (!client.isLogged()) {
        _lastDesktopSync[client] = currentTime;
        continue;
      }
      final lastSync = _lastDesktopSync.putIfAbsent(client, () => currentTime);
      if (currentTime.difference(lastSync) < desktopSyncStallTimeout ||
          !_recoveringDesktopSync.add(client)) {
        continue;
      }
      _lastDesktopSync[client] = currentTime;
      unawaited(_recoverDesktopSync(client));
    }
  }

  Future<void> _recoverDesktopSync(Client client) async {
    try {
      Logs().w('Restarting stalled sync for ${client.clientName}');
      // Re-enabling backgroundSync alone would reuse the pending sync request.
      final oldHttpClient = client.httpClient;
      if (oldHttpClient is TimeoutHttpClient) {
        oldHttpClient.inner.close();
      } else {
        oldHttpClient.close();
      }
      await client.abortSync();
      if (!mounted || !widget.clients.contains(client) || !client.isLogged()) {
        return;
      }
      client.httpClient = FixedTimeoutHttpClient(
        CustomHttpClient.createHTTPClient(),
        ClientManager.networkRequestTimeout,
      );
      client.backgroundSync = true;
    } catch (e, s) {
      Logs().e('Unable to restart stalled sync', e, s);
    } finally {
      _recoveringDesktopSync.remove(client);
    }
  }

  @override
  void dispose() {
    _listener?.dispose();
    _desktopSyncWatchdog?.cancel();
    onFocusSub?.cancel();
    onBlurSub?.cancel();

    for (final sub in onRoomKeyRequestSub.values) {
      sub.cancel();
    }
    for (final sub in onKeyVerificationRequestSub.values) {
      sub.cancel();
    }
    for (final sub in onLogoutSub.values) {
      sub.cancel();
    }
    for (final sub in onNotification.values) {
      sub.cancel();
    }
    for (final sub in onReadNotifications.values) {
      sub.cancel();
    }
    for (final indexer in searchIndexers.values) {
      unawaited(indexer.dispose());
    }
    searchIndexers.clear();
    for (final sub in onSyncStatus.values) {
      sub.cancel();
    }
    for (final sub in onUiaRequest.values) {
      sub.cancel();
    }
    onRoomKeyRequestSub.clear();
    onKeyVerificationRequestSub.clear();
    onLogoutSub.clear();
    onNotification.clear();
    onReadNotifications.clear();
    onSyncStatus.clear();
    onUiaRequest.clear();

    voiceMessageEventId.dispose();
    eventJumpRequest.dispose();

    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Provider(create: (_) => this, child: widget.child);
  }

  Future<void> dehydrateAction(BuildContext context) async {
    final l10n = L10n.of(context);
    final response = await showOkCancelAlertDialog(
      context: context,
      isDestructive: true,
      title: l10n.dehydrate,
      message: l10n.dehydrateWarning,
    );
    if (response != OkCancelResult.ok) {
      return;
    }
    if (!context.mounted) return;
    final result = await showFutureLoadingDialog(
      context: context,
      future: client.exportDump,
    );
    final export = result.result;
    if (export == null) return;

    final exportBytes = Uint8List.fromList(const Utf8Codec().encode(export));

    final exportFileName =
        'hermes-export-${DateFormat(DateFormat.YEAR_MONTH_DAY).format(DateTime.now())}.hermesbackup';

    final file = MatrixFile(bytes: exportBytes, name: exportFileName);
    if (!context.mounted) return;
    file.save(context);
  }
}

enum CallPosition { fullScreen, top }
