import 'dart:async';
import 'dart:convert';

import 'package:anythink_orders/src/anythink/session.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

/// Like the real plugin: writes take time and run in order.
class MemoryStore implements SessionStore {
  MemoryStore([this.delay = Duration.zero]);

  final Duration delay;
  AnythinkSession? saved;
  bool broken = false;
  Future<void> _last = Future.value();

  @override
  Future<AnythinkSession?> read() async =>
      broken ? throw PlatformException(code: 'locked') : saved;

  @override
  Future<void> write(AnythinkSession? session) {
    if (broken) return Future.error(PlatformException(code: 'locked'));
    return _last = _last.then(
      (_) => Future.delayed(delay, () => saved = session),
    );
  }
}

/// Follows the token rules in the docs: 30-minute access tokens and refresh
/// tokens that work once.
class FakeAnythink {
  String accessToken = '';
  String refreshToken = '';
  int refreshCalls = 0;
  int created = 0;
  final revoked = <String>[];
  Map<String, dynamic>? registered;
  int refreshStatus = 200;
  bool offline = false;
  Completer<void>? holdRefresh;
  Uri lastUrl = Uri();
  int _issued = 0;

  final orders = <Map<String, dynamic>>[
    {
      'id': 1,
      'created_at': '2026-12-25T16:03:05.556143Z',
      'reference': 'A-1',
      'item': 'Desk lamp',
      'quantity': 2,
      'total': 39.9,
      'status': 'new',
    },
  ];

  Future<http.Response> handle(http.Request request) async {
    if (offline) throw http.ClientException('No route to host');
    lastUrl = request.url;
    final body = request.body.isEmpty
        ? const <String, dynamic>{}
        : jsonDecode(request.body) as Map<String, dynamic>;

    switch (request.url.path) {
      case '/org/1/auth/v1/token':
        return body['password'] == 'right'
            ? _issue()
            : http.Response('Invalid email or password', 401);
      case '/org/1/auth/v1/refresh':
        refreshCalls++;
        await holdRefresh?.future;
        if (refreshStatus != 200) return http.Response('', refreshStatus);
        return body['token'] == refreshToken
            ? _issue()
            : http.Response('Invalid refresh token', 401);
      case '/org/1/auth/v1/logout':
        revoked.add(body['token'] as String);
        return http.Response('', 204);
      case '/org/1/auth/v1/register':
        registered = body;
        return http.Response('', 200);
    }

    if (request.headers['Authorization'] != 'Bearer $accessToken') {
      return http.Response('{"title":"Unauthorized","status":401}', 401);
    }
    if (request.method == 'POST') {
      created++;
      final order = {
        ...body,
        'id': orders.length + 1,
        'created_at': '2026-12-25T17:00:00Z',
      };
      orders.insert(0, order);
      return http.Response(jsonEncode(order), 201);
    }
    final page = int.parse(request.url.queryParameters['page']!);
    final size = int.parse(request.url.queryParameters['pageSize']!);
    return http.Response(
      jsonEncode({
        'items': orders.skip((page - 1) * size).take(size).toList(),
        'page': page,
        'total_items': orders.length,
        'has_next_page': page * size < orders.length,
      }),
      200,
    );
  }

  http.Response _issue() {
    _issued++;
    accessToken = 'access-$_issued';
    refreshToken = 'refresh-$_issued';
    return http.Response(
      jsonEncode({
        'access_token': accessToken,
        'refresh_token': refreshToken,
        'expires_in': 1800,
      }),
      200,
    );
  }
}
