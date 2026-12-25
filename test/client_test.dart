import 'dart:async';
import 'dart:convert';

import 'package:anythink_orders/src/anythink/client.dart';
import 'package:anythink_orders/src/anythink/errors.dart';
import 'package:anythink_orders/src/anythink/session.dart';
import 'package:anythink_orders/src/orders/order.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'support.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeAnythink server;
  late MemoryStore store;
  late DateTime now;
  late Future<http.Response> Function(http.Request) handler;
  late AnythinkClient client;

  void start([Duration storeDelay = Duration.zero]) {
    server = FakeAnythink();
    store = MemoryStore(storeDelay);
    now = DateTime.utc(2027);
    handler = server.handle;
    client = AnythinkClient(
      apiUrl: Uri.parse('https://api.example.test'),
      projectId: '1',
      store: store,
      httpClient: MockClient((request) => handler(request)),
      now: () => now,
    );
  }

  setUp(start);

  Future<AnythinkPage<Order>> orders() => client.list('orders', Order.fromJson);
  Future<void> signIn([String email = 'a@b.c']) =>
      client.signIn(email: email, password: 'right');
  void expire() => now = now.add(const Duration(minutes: 31));

  /// Storage errors go to crash reporting instead of the caller.
  Future<int> storageReports(Future<void> Function() run) async {
    var reports = 0;
    final original = FlutterError.onError;
    FlutterError.onError = (_) => reports++;
    try {
      await run();
    } finally {
      FlutterError.onError = original;
    }
    return reports;
  }

  test('signs in and reads a page of records', () async {
    await signIn();
    final page = await orders();

    expect(page.items.single.item, 'Desk lamp');
    expect(page.items.single.total, 39.9);
    expect(page.hasNextPage, isFalse);
    expect(server.lastUrl.path, '/org/1/entities/orders/items');
    expect(server.lastUrl.queryParameters, {
      'page': '1',
      'pageSize': '25',
      'sortBy': 'id',
      'sortDirection': 'asc',
    });
  });

  group('refresh', () {
    test('calls made at the same moment share one', () async {
      await signIn();
      expire();
      await Future.wait([for (var i = 0; i < 5; i++) orders()]);
      expect(server.refreshCalls, 1);
    });

    test('a 401 before the expiry time refreshes and repeats once', () async {
      await signIn();
      server.accessToken = 'revoked-on-server';

      final order = await client.create('orders', {
        'reference': 'A-2',
      }, Order.fromJson);

      expect(order.reference, 'A-2');
      expect(server.refreshCalls, 1);
      expect(server.created, 1);
    });

    test(
      'a call refused after another one refreshed uses the new session',
      () async {
        await signIn();
        final answers = [Completer<void>(), Completer<void>()];
        var calls = 0;
        handler = (request) async {
          if (request.method == 'GET' && calls < 2) {
            await answers[calls++].future;
            return http.Response('', 401);
          }
          return server.handle(request);
        };
        final both = [orders(), orders()];
        await pumpEventQueue();
        answers[0].complete();
        await both[0];
        answers[1].complete();
        await both[1];
        expect(server.refreshCalls, 1);
      },
    );

    test(
      'the new token is saved before the app sees the new session',
      () async {
        start(const Duration(milliseconds: 5));
        await signIn();
        expire();
        final savedWhenSeen = <String?>[];
        client.session.addListener(
          () => savedWhenSeen.add(store.saved?.refreshToken),
        );
        await orders();
        expect(savedWhenSeen, [server.refreshToken]);
      },
    );

    test('being offline keeps the user signed in', () async {
      await signIn();
      expire();
      server.offline = true;
      await expectLater(orders(), throwsA(isA<AnythinkOffline>()));
      expect(client.session.value, isNotNull);
      expect(store.saved, isNotNull);

      server.offline = false;
      expect((await orders()).items, hasLength(1));
    });

    test('a server error keeps the user signed in', () async {
      await signIn();
      expire();
      server.refreshStatus = 503;
      await expectLater(orders(), throwsA(isA<AnythinkApiException>()));
      expect(client.session.value, isNotNull);
    });

    test("a hotel's Wi-Fi page keeps the user signed in", () async {
      await signIn();
      expire();
      handler = (_) async => http.Response('<html>Welcome</html>', 200);
      await expectLater(orders(), throwsA(isA<AnythinkUnreadable>()));
      expect(client.session.value, isNotNull);
    });

    test('a slow answer is still used after the caller gave up', () {
      fakeAsync((async) {
        start();
        handler = (request) async {
          final response = await server.handle(request);
          if (request.url.path.endsWith('refresh')) {
            await Future<void>.delayed(const Duration(seconds: 25));
          }
          return response;
        };
        signIn();
        async.elapse(const Duration(seconds: 1));
        expire();

        Object? first;
        orders().then(
          (_) {},
          onError: (Object error) {
            first = error;
          },
        );
        async.elapse(const Duration(seconds: 21));
        expect(first, isA<AnythinkOffline>());

        async.elapse(const Duration(seconds: 5));
        AnythinkPage<Order>? second;
        orders().then((page) => second = page);
        async.elapse(const Duration(seconds: 1));
        expect(second?.items, hasLength(1));
        expect(server.refreshCalls, 1);
      });
    });

    for (final status in [400, 401]) {
      test('$status signs the user out', () async {
        await signIn();
        expire();
        server.refreshStatus = status;
        await expectLater(orders(), throwsA(isA<AnythinkSignedOut>()));
        expect(client.session.value, isNull);
        expect(store.saved, isNull);
      });
    }
  });

  group('sign out', () {
    test('revokes the refresh token', () async {
      await signIn();
      await client.signOut();
      expect(client.session.value, isNull);
      expect(store.saved, isNull);
      expect(server.revoked, [server.refreshToken]);
    });

    test('works offline', () async {
      await signIn();
      server.offline = true;
      await client.signOut();
      expect(client.session.value, isNull);
      expect(store.saved, isNull);
    });

    // The refresh can end before, during or after the delete.
    for (final (name, early) in [('during', true), ('after', false)]) {
      test('wins over a refresh that ends $name it', () async {
        start(const Duration(milliseconds: 5));
        await signIn();
        expire();
        server.holdRefresh = Completer();
        final pending = expectLater(
          orders(),
          throwsA(isA<AnythinkSignedOut>()),
        );
        await pumpEventQueue();

        final signOut = client.signOut();
        if (early) server.holdRefresh!.complete();
        await signOut;
        if (!early) server.holdRefresh!.complete();
        await pending;
        await pumpEventQueue();

        expect(client.session.value, isNull);
        expect(store.saved, isNull);
        expect(server.revoked, contains(server.refreshToken));
      });
    }

    test('wins over a refresh that is being saved', () async {
      start(const Duration(milliseconds: 20));
      await signIn();
      expire();
      final pending = expectLater(orders(), throwsA(isA<AnythinkSignedOut>()));
      await pumpEventQueue();
      expect(server.refreshCalls, 1);
      await client.signOut();
      await pending;
      await pumpEventQueue();

      expect(client.session.value, isNull);
      expect(store.saved, isNull);
      expect(server.revoked, contains(server.refreshToken));
    });
  });

  test("one user's write is never repeated as the next user", () async {
    final answer = Completer<void>();
    final writes = <String?>[];
    handler = (request) async {
      if (request.url.path.endsWith('/items') && request.method == 'POST') {
        writes.add(request.headers['Authorization']);
        if (writes.length == 1) {
          await answer.future;
          return http.Response('', 401);
        }
      }
      return server.handle(request);
    };
    await signIn('alice');
    final pending = expectLater(
      client.create('orders', {'reference': 'A-9'}, Order.fromJson),
      throwsA(isA<AnythinkSignedOut>()),
    );
    await pumpEventQueue();
    await client.signOut();
    await signIn('bob');
    answer.complete();
    await pending;

    expect(writes, ['Bearer access-1']);
    expect(client.session.value, isNotNull);
  });

  test('a write without an answer says it may have been saved', () {
    fakeAsync((async) {
      start();
      signIn();
      async.elapse(const Duration(seconds: 1));
      handler = (_) => Completer<http.Response>().future;
      final errors = <Object>[];
      orders().then((_) {}, onError: errors.add);
      client
          .create('orders', {'reference': 'A-2'}, Order.fromJson)
          .then((_) {}, onError: errors.add);
      async.elapse(const Duration(seconds: 21));

      expect(errors, [
        isA<AnythinkOffline>().having((e) => e.mayHaveBeenSaved, 'read', false),
        isA<AnythinkOffline>().having((e) => e.mayHaveBeenSaved, 'write', true),
      ]);
    });
  });

  group('storage', () {
    test('a saved session is restored without a request', () async {
      store.saved = AnythinkSession(
        accessToken: 'a',
        refreshToken: 'r',
        expiresAt: now.add(const Duration(minutes: 5)),
      );
      server.offline = true;
      await client.restore();
      expect(client.session.value!.accessToken, 'a');
    });

    test('the app starts when it cannot be read', () async {
      store.broken = true;
      expect(await storageReports(client.restore), 1);
      expect(client.session.value, isNull);
    });

    test('a failed save keeps the session that is in use', () async {
      await signIn();
      expire();
      store.broken = true;
      expect(await storageReports(orders), 1);
      expect((await orders()).items, hasLength(1));
      expect(server.refreshCalls, 1);
    });

    test('a failed delete still signs out and revokes', () async {
      await signIn();
      store.broken = true;
      expect(await storageReports(client.signOut), 1);
      expect(client.session.value, isNull);
      expect(server.revoked, [server.refreshToken]);
    });

    test('the secure store returns what it saved', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final secure = SecureSessionStore('key');
      expect(await secure.read(), isNull);
      await secure.write(
        AnythinkSession(accessToken: 'a', refreshToken: 'r', expiresAt: now),
      );
      final read = await secure.read();
      expect(read!.toJson(), {
        'access_token': 'a',
        'refresh_token': 'r',
        'expires_at': '2027-01-01T00:00:00.000Z',
      });
      await secure.write(null);
      expect(await secure.read(), isNull);
    });
  });

  group('errors', () {
    AnythinkApiException read(int status, String body) =>
        AnythinkApiException.fromResponse(http.Response(body, status));

    test('plain text', () {
      expect(
        read(401, 'Invalid email or password').message,
        'Invalid email or password',
      );
    });

    test('problem JSON with field errors', () {
      final error = read(
        400,
        jsonEncode({
          'title': 'One or more validation errors occurred.',
          'errors': {
            'Email': ['The Email field is required.'],
          },
          'traceId': '00-abc',
        }),
      );
      expect(error.message, 'The Email field is required.');
      expect(error.fieldErrors.keys, ['Email']);
      expect(error.traceId, '00-abc');
    });

    test('rate limit', () {
      final body = '{"error":"Rate limit exceeded","retry_after":12}';
      expect(read(429, body).message, 'Rate limit exceeded');
    });

    test('empty, a web page or an unknown shape', () {
      expect(read(403, '').message, "Your account isn't allowed to do that.");
      for (final body in ['', '<html>Bad Gateway</html>', '{"message":[1]}']) {
        expect(read(502, body).message, 'Something went wrong (502).');
      }
    });

    test('a record this app cannot read', () async {
      await signIn();
      server.orders.first['created_at'] = null;
      await expectLater(
        orders(),
        throwsA(
          isA<AnythinkUnreadable>().having((e) => e.cause, 'cause', isNotNull),
        ),
      );
    });
  });

  test('an order the API stored without its required fields is readable', () {
    final order = Order.fromJson({
      'id': 2,
      'created_at': '2026-12-25T16:03:06.698706Z',
      'reference': 'A-2',
      'item': null,
      'quantity': null,
      'total': null,
      'status': 'new',
    });
    expect(order.item, isNull);
    expect(order.quantity, isNull);
  });
}
