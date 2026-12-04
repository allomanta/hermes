import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hermes/l10n/l10n.dart';
import 'package:hermes/widgets/future_loading_dialog.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('closing the dialog with back cancels the work', (tester) async {
    var cancelled = 0;
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showFutureLoadingDialog(
              context: context,
              future: () => Completer<void>().future,
              onCancel: () => cancelled++,
            ),
            child: const Text('start'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('start'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LoadingDialog<void>), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(LoadingDialog<void>), findsNothing);
    expect(cancelled, 1);
  });
}
