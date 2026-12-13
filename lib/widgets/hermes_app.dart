// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:async';

import 'dart:developer';
import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter_localizations/flutter_localizations.dart' as legacy;
import 'package:go_router/go_router.dart';
import 'package:hermes/config/app_config.dart';
import 'package:hermes/config/routes.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/config/themes.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/utils/column_layout_controller.dart';
import 'package:hermes/widgets/app_lock.dart';
import 'package:hermes/widgets/escape_back_handler.dart';
import 'package:hermes/widgets/interface_scale.dart';
import 'package:hermes/widgets/layouts/call_overlay.dart';
import 'package:hermes/widgets/theme_builder.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../utils/custom_scroll_behaviour.dart';
import 'matrix.dart';

class HermesApp extends StatelessWidget {
  final Widget? testWidget;
  final List<Client> clients;
  final ({String? pincode, bool useBiometrics}) appLockSettings;
  final SharedPreferences store;
  final Locale? locale;

  const HermesApp({
    super.key,
    this.testWidget,
    required this.clients,
    required this.store,
    required this.appLockSettings,
    this.locale,
  });

  /// getInitialLink may rereturn the value multiple times if this view is
  /// opened multiple times for example if the user logs out after they logged
  /// in with qr code or magic link.
  static bool gotInitialLink = false;

  // Router must be outside of build method so that hot reload does not reset
  // the current path.
  static final GoRouter router = GoRouter(
    routes: AppRoutes.routes,
    debugLogDiagnostics: true,
    redirect: (context, state) {
      // Workaround for content sharings passed to go router:
      if ({'content', 'sharemedia-im.hermes.app'}.contains(state.uri.scheme)) {
        Logs().d('Ignore content sharing handling in go router', state.uri);
        return '/';
      }

      if (state.uri.scheme == 'matrix') {
        debugger();
        final type = state.uri.pathSegments.first;
        final id = state.uri.pathSegments[1];
        switch (type) {
          case 'roomid':
            final roomId = '!$id';
            return '/rooms/$roomId';
          case 'r':
            final alias = '#$id';
            return '/rooms/newprivatechat#$alias';
          case 'u':
            final userId = '@$id';
            return '/rooms/newprivatechat#$userId';
        }
      }

      // Pass deep links to app:
      if (state.uri.toString().startsWith(AppConfig.deepLinkPrefix)) {
        return '/rooms/newprivatechat#${state.uri}';
      }
      return null;
    },
  );

  @override
  Widget build(BuildContext context) {
    final app = ThemeBuilder(
      builder: (context, themeMode, primaryColor) => MaterialApp.router(
        title: AppSettings.applicationName.value,
        themeMode: themeMode,
        debugShowCheckedModeBanner: false,
        locale: locale,
        theme: PantheonThemes.buildTheme(
          context,
          Brightness.light,
          primaryColor,
        ),
        darkTheme: PantheonThemes.buildTheme(
          context,
          Brightness.dark,
          primaryColor,
        ),
        scrollBehavior: CustomScrollBehavior(),
        localizationsDelegates: [
          ...L10n.localizationsDelegates,
          ...GlobalMaterialLocalizations.delegates,
          // Packages like emoji_picker_flutter still use package:flutter/material.dart:
          // ignore: deprecated_member_use
          legacy.GlobalMaterialLocalizations.delegate,
          ...GlobalCupertinoLocalizations.delegates,
        ],
        supportedLocales: L10n.supportedLocales,
        routerConfig: router,
        builder: (context, child) => AppLockWidget(
          pincode: appLockSettings.pincode,
          useBiometrics: appLockSettings.useBiometrics,
          isLoggedIn: clients.any((client) => client.isLogged()),
          // Need a navigator above the Matrix widget for
          // displaying dialogs
          child: Matrix(
            clients: clients,
            store: store,
            child: EscapeBackHandler(
              onBack: () => unawaited(router.routerDelegate.popRoute()),
              child: CallOverlay(
                child: testWidget ?? child ?? const SizedBox.shrink(),
              ),
            ),
          ),
        ),
      ),
    );
    return InterfaceScale(
      child: ChangeNotifierProvider(
        create: (_) => ColumnLayoutController(
          columnWidth: PantheonThemes.columnWidth,
          navigation: router.routeInformationProvider,
        ),
        child: Consumer<ColumnLayoutController>(
          builder: (_, controller, _) =>
              ColumnLayoutScope(controller: controller, child: app),
        ),
      ),
    );
  }
}
