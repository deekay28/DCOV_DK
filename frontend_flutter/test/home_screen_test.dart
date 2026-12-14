import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dcov_field/screens/home_screen.dart';
import 'package:dcov_field/screens/verify_screen.dart';
import 'package:dcov_field/services/app_state.dart';
import 'package:dcov_field/services/local_store.dart';
import 'package:dcov_field/theme/dcov_theme.dart';

void main() {
  testWidgets('Home shows quick actions and Present toggles presentation mode', (tester) async {
    tester.view.physicalSize = const Size(412 * 3, 915 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final app = AppState(await LocalStore.open());
    VerifyStart? started;
    await tester.pumpWidget(MaterialApp(theme: DcovTheme.light(), home: Scaffold(
        body: ListenableBuilder(listenable: app, builder: (_, __) => HomeScreen(
            app: app, onStart: (s) => started = s, onOpen: (_) {}, onTab: (_) {})))));
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Start a check'), findsOneWidget);
    expect(find.text('Photograph a part'), findsOneWidget);
    expect(find.text('TODAY'), findsOneWidget);
    await tester.tap(find.text('Scan code'));
    expect(started, VerifyStart.scan);
    await tester.tap(find.text('Type marking'));
    expect(started, VerifyStart.type);

    final present = find.text('Present');
    await tester.scrollUntilVisible(present, 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(present);
    await tester.pump();
    expect(app.presentationMode, isTrue);
    expect(find.text('Presenting'), findsOneWidget);
  });

  test('presentation mode and theme default persist', () async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final store = await LocalStore.open();
    expect(store.themeMode, 'system');
    expect(store.presentationMode, isFalse);
    await store.setPresentationMode(true);
    expect(store.presentationMode, isTrue);
  });
}
