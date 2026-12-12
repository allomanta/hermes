import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hermes/config/chat_route_parameters.dart';
import 'package:material_ui/material_ui.dart';

class _Chat extends StatefulWidget {
  const _Chat({required this.eventId, required this.body, super.key});

  final String? eventId;
  final String? body;

  static int created = 0;
  static final seen = <(String?, String?)>[];

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  @override
  void initState() {
    super.initState();
    _Chat.created++;
  }

  @override
  Widget build(BuildContext context) {
    _Chat.seen.add((widget.eventId, widget.body));
    return const Scaffold(body: Text('Chat'));
  }
}

void main() {
  testWidgets('child pages keep the chat and its link parameters', (
    tester,
  ) async {
    _Chat.created = 0;
    _Chat.seen.clear();
    final router = GoRouter(
      initialLocation: '/rooms/!a?event=e1&body=shared',
      routes: [
        GoRoute(
          path: '/rooms',
          builder: (_, _) => const SizedBox(),
          routes: [
            GoRoute(
              path: ':roomid',
              pageBuilder: (context, state) {
                final chat = ChatRouteParameters.of(state);
                return MaterialPage(
                  key: state.pageKey,
                  child: _Chat(
                    key: chat.pageKey('main'),
                    eventId: chat.eventId,
                    body: chat.body,
                  ),
                );
              },
              routes: [
                GoRoute(
                  path: 'details',
                  builder: (_, _) => const Scaffold(body: Text('Details')),
                ),
              ],
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.pumpAndSettle();
    expect(_Chat.created, 1);
    expect(_Chat.seen.last, ('e1', 'shared'));

    router.push('/rooms/!a/details');
    await tester.pumpAndSettle();
    expect(find.text('Details'), findsOneWidget);
    expect(_Chat.created, 1);
    expect(_Chat.seen.last, ('e1', null));

    router.pop();
    await tester.pumpAndSettle();
    expect(_Chat.created, 1);
    expect(_Chat.seen.last.$1, 'e1');

    router.go('/rooms/!a?event=e2');
    await tester.pumpAndSettle();
    expect(_Chat.created, 1);
    expect(_Chat.seen.last, ('e2', null));

    router.go('/rooms/!a?event=e2&client=main');
    await tester.pumpAndSettle();
    expect(_Chat.created, 1);

    router.go('/rooms/!a?event=e2&client=other');
    await tester.pumpAndSettle();
    expect(_Chat.created, 2);

    router.go('/rooms/!b');
    await tester.pumpAndSettle();
    expect(_Chat.created, 3);
    expect(tester.takeException(), isNull);
  });
}
