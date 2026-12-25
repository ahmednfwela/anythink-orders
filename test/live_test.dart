import 'dart:io';

import 'package:anythink_orders/src/anythink/client.dart';
import 'package:anythink_orders/src/anythink/errors.dart';
import 'package:anythink_orders/src/orders/order.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

/// Runs against a real project when two confirmed users are given:
/// LIVE_ALICE=email:password LIVE_BOB=email:password flutter test test/live_test.dart
void main() {
  // GitHub passes a missing secret as an empty string.
  final alice = Platform.environment['LIVE_ALICE'] ?? '';
  final bob = Platform.environment['LIVE_BOB'] ?? '';

  AnythinkClient newClient([DateTime Function() now = DateTime.now]) =>
      AnythinkClient(
        apiUrl: Uri.parse('https://api.uk01-lon.anythink.cloud'),
        projectId: '85425686',
        store: MemoryStore(),
        now: now,
      );

  Future<void> signIn(AnythinkClient client, String account) {
    final split = account.indexOf(':');
    return client.signIn(
      email: account.substring(0, split),
      password: account.substring(split + 1),
    );
  }

  group('live project', () {
    test('each user reads only their own orders', () async {
      final a = newClient();
      final b = newClient();
      await signIn(a, alice);
      await signIn(b, bob);

      final reference = 'T-${DateTime.now().millisecondsSinceEpoch}';
      await a.create('orders', {
        'reference': reference,
        'item': 'Notebook',
        'quantity': 3,
        'total': 12.5,
      }, Order.fromJson);

      Future<List<String>> read(AnythinkClient client) async => [
        for (final order in (await client.list(
          'orders',
          Order.fromJson,
          descending: true,
        )).items)
          order.reference,
      ];
      expect(await read(a), contains(reference));
      expect(await read(b), isNot(contains(reference)));
    });

    test('five calls at once on an expired session all succeed', () async {
      var now = DateTime.now();
      final client = newClient(() => now);
      await signIn(client, alice);
      final before = client.session.value!.refreshToken;
      now = now.add(const Duration(minutes: 31));

      await Future.wait([
        for (var i = 0; i < 5; i++) client.list('orders', Order.fromJson),
      ]);
      expect(client.session.value!.refreshToken, isNot(before));
    });

    test('a wrong password gives a readable message', () async {
      final email = alice.split(':').first;
      await expectLater(
        newClient().signIn(email: email, password: 'wrong'),
        throwsA(
          isA<AnythinkApiException>()
              .having((e) => e.statusCode, 'statusCode', 401)
              .having((e) => e.message, 'message', 'Invalid email or password'),
        ),
      );
    });
  }, skip: alice.isEmpty || bob.isEmpty ? 'needs two live accounts' : null);
}
