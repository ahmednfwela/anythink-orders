import 'package:anythink_orders/main.dart';
import 'package:anythink_orders/src/anythink/client.dart';
import 'package:anythink_orders/src/anythink/session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

const _email = String.fromEnvironment('LIVE_EMAIL');
const _password = String.fromEnvironment('LIVE_PASSWORD');

/// Runs on a phone or simulator, with the real Keychain or Keystore and the
/// live project.
void main() {
  // A simulator can turn on accessibility after the test starts. The test
  // framework reports that as a leak, so keep it off.
  IntegrationTestWidgetsFlutterBinding.ensureInitialized()
          .platformDispatcher
          .semanticsEnabledTestValue =
      false;

  AnythinkClient newClient() => AnythinkClient(
    apiUrl: Uri.parse('https://api.uk01-lon.anythink.cloud'),
    projectId: '85425686',
    store: SecureSessionStore('integration_test_session'),
  );

  testWidgets('the session is still there after a restart', (tester) async {
    final first = newClient();
    await tester.pumpWidget(OrdersApp(key: UniqueKey(), client: first));
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), _email);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Password'),
      _password,
    );
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await _waitFor(tester, find.textContaining('My orders ('));

    final second = newClient();
    await second.restore();
    await tester.pumpWidget(OrdersApp(key: UniqueKey(), client: second));
    await _waitFor(tester, find.textContaining('My orders ('));

    await tester.tap(find.byTooltip('Sign out'));
    await _waitFor(tester, find.widgetWithText(FilledButton, 'Sign in'));
    final third = newClient();
    await third.restore();
    expect(third.session.value, isNull);
  }, skip: _email.isEmpty);
}

Future<void> _waitFor(WidgetTester tester, Finder finder) async {
  for (var i = 0; i < 100; i++) {
    await tester.pump(const Duration(milliseconds: 200));
    if (finder.evaluate().isNotEmpty) return;
  }
  expect(finder, findsOneWidget);
}
