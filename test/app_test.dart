import 'dart:async';

import 'package:anythink_orders/main.dart';
import 'package:anythink_orders/src/anythink/client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'support.dart';

void main() {
  late FakeAnythink server;
  late Future<http.Response> Function(http.Request) handler;

  setUp(() {
    server = FakeAnythink();
    handler = server.handle;
  });

  Finder field(String label) => find.widgetWithText(TextFormField, label);

  Future<void> start(WidgetTester tester) => tester.pumpWidget(
    OrdersApp(
      client: AnythinkClient(
        apiUrl: Uri.parse('https://api.example.test'),
        projectId: '1',
        store: MemoryStore(),
        httpClient: MockClient((request) => handler(request)),
      ),
    ),
  );

  /// A few frames, for when a spinner keeps [WidgetTester.pumpAndSettle] busy.
  Future<void> pumpFrames(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  Future<void> signIn(WidgetTester tester, [String password = 'right']) async {
    await tester.enterText(field('Email'), 'a@b.c');
    await tester.enterText(field('Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await pumpFrames(tester);
  }

  Future<void> fillOrder(WidgetTester tester) async {
    await tester.tap(find.text('New order'));
    await pumpFrames(tester);
    await tester.enterText(field('Reference'), 'A-2');
    await tester.enterText(field('Item'), 'Chair');
  }

  testWidgets('sign in, add an order, sign out', (tester) async {
    await start(tester);
    await signIn(tester);
    expect(find.text('Desk lamp'), findsOneWidget);
    expect(find.text('39.90'), findsOneWidget);

    await fillOrder(tester);
    await tester.enterText(field('Quantity'), 'two');
    await tester.enterText(field('Total (optional)'), '1,234');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Enter a whole number, 1 or more'), findsOneWidget);
    expect(find.text('Enter an amount like 39.90'), findsOneWidget);
    expect(server.created, 0);

    await tester.enterText(field('Quantity'), '2');
    await tester.enterText(field('Total (optional)'), '39,95');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(find.text('Chair'), findsOneWidget);
    expect(find.text('My orders (2)'), findsOneWidget);
    expect(server.orders.first, containsPair('quantity', 2));
    expect(server.orders.first, containsPair('total', 39.95));

    await tester.tap(find.byTooltip('Sign out'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  testWidgets('create an account, then sign in', (tester) async {
    await start(tester);
    await tester.tap(find.text('Create an account'));
    await tester.pumpAndSettle();
    await tester.enterText(field('First name'), 'Alice');
    await tester.enterText(field('Last name'), 'Smith');
    await tester.enterText(field('Email'), 'a@b.c');
    await tester.enterText(field('Password'), 'right');
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pumpAndSettle();

    expect(server.registered, {
      'first_name': 'Alice',
      'last_name': 'Smith',
      'email': 'a@b.c',
      'password': 'right',
    });
    expect(find.textContaining('confirmation link'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  testWidgets("a wrong password shows the server's message", (tester) async {
    await start(tester);
    await signIn(tester, 'wrong');
    expect(find.text('Invalid email or password'), findsOneWidget);
  });

  testWidgets('loads the next page', (tester) async {
    tester.view.physicalSize = const Size(400, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    server.orders.addAll([
      for (var id = 2; id <= 30; id++)
        {...server.orders.first, 'id': id, 'item': 'Item $id'},
    ]);
    await start(tester);
    await signIn(tester);
    expect(find.text('Item 25'), findsOneWidget);
    expect(find.text('Item 26'), findsNothing);

    await tester.tap(find.text('Load more'));
    await tester.pumpAndSettle();
    expect(find.text('Item 2'), findsOneWidget);
    expect(find.text('Item 30'), findsOneWidget);
    expect(find.text('Load more'), findsNothing);
  });

  testWidgets('losing the connection offers a retry, not a sign-in page', (
    tester,
  ) async {
    await start(tester);
    await signIn(tester);
    server.offline = true;
    await tester.fling(find.text('Desk lamp'), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();
    expect(find.textContaining("Can't reach the server"), findsOneWidget);

    server.offline = false;
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Desk lamp'), findsOneWidget);
    expect(find.text('Retry'), findsNothing);
  });

  testWidgets('an unreadable answer is not shown as an empty list', (
    tester,
  ) async {
    handler = (request) async => request.method == 'GET'
        ? http.Response('<html>Welcome</html>', 200)
        : server.handle(request);
    await start(tester);
    await signIn(tester);
    expect(find.text('No orders yet.'), findsNothing);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('an order saved while the list is loading shows up', (
    tester,
  ) async {
    final answer = Completer<void>();
    var loads = 0;
    handler = (request) async {
      final response = await server.handle(request);
      if (request.method == 'GET' && loads++ == 0) await answer.future;
      return response;
    };
    await start(tester);
    await signIn(tester);
    await fillOrder(tester);
    await tester.tap(find.text('Save'));
    await pumpFrames(tester);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('Chair'), findsOneWidget);
  });

  testWidgets('an order whose answer got lost shows up after Cancel', (
    tester,
  ) async {
    await start(tester);
    await signIn(tester);
    handler = (request) async {
      final response = await server.handle(request);
      return request.method == 'POST'
          ? throw http.ClientException('Connection closed')
          : response;
    };
    await fillOrder(tester);
    await tester.tap(find.text('Save'));
    await pumpFrames(tester);
    expect(find.textContaining('Check whether this was saved'), findsOneWidget);
    expect(find.text('Chair'), findsOneWidget, reason: 'only in the form');

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Chair'), findsOneWidget);
  });

  testWidgets('the form stays open until the order is saved', (tester) async {
    await start(tester);
    await signIn(tester);
    final answer = Completer<void>();
    handler = (request) async {
      final response = await server.handle(request);
      if (request.method == 'POST') await answer.future;
      return response;
    };
    await fillOrder(tester);
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.tapAt(const Offset(5, 5));
    await pumpFrames(tester);
    expect(find.text('Saving…'), findsOneWidget);

    answer.complete();
    await tester.pumpAndSettle();
    expect(find.text('Chair'), findsOneWidget);
  });

  testWidgets('no form stays open when the session ends', (tester) async {
    final answer = Completer<void>();
    handler = (request) async {
      if (request.method == 'GET') {
        await answer.future;
        return http.Response('', 401);
      }
      return server.handle(request);
    };
    server.refreshStatus = 401;
    await start(tester);
    await signIn(tester);
    await fillOrder(tester);
    answer.complete();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  testWidgets('works with a screen reader and large text on a small phone', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final semantics = tester.ensureSemantics();

    Future<void> check() async {
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    }

    await start(tester);
    await check();
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Sign in'));
    await signIn(tester);
    await check();
    await fillOrder(tester);
    await check();
    semantics.dispose();
  });
}
