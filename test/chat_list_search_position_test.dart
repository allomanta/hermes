import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/config/setting_keys.dart';
import 'package:hermes/pages/chat_list/chat_list_header.dart';
import 'package:hermes/widgets/hermes_app.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'utils/test_client.dart';

void main() {
  late Client client;
  setUpAll(() async {
    client = await prepareTestClient();
    client.backgroundSync = false;
  });

  testWidgets('the search bar moves to the bottom when the setting changes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      HermesApp(
        clients: [client],
        store: await SharedPreferences.getInstance(),
        appLockSettings: (pincode: null, useBiometrics: false),
      ),
    );
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final field = find.byType(ChatListSearchField);
    expect(tester.getCenter(field).dy, lessThan(100));
    expect(find.byType(ChatListBottomSearchBar), findsNothing);

    await AppSettings.chatListSearchAtBottom.setItem(true);
    await tester.pump();
    expect(find.byType(ChatListBottomSearchBar), findsOneWidget);
    expect(tester.getCenter(field).dy, greaterThan(700));
    expect(
      tester.getTopLeft(find.byType(FloatingActionButton)).dy,
      lessThan(tester.getTopLeft(find.byType(ChatListBottomSearchBar)).dy),
    );

    await AppSettings.chatListSearchAtBottom.setItem(false);
    await tester.pump();
    expect(tester.getCenter(field).dy, lessThan(100));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 30));
  });
}
