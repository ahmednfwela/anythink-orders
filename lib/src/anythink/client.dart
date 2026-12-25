import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'errors.dart';
import 'session.dart';

class AnythinkPage<T> {
  const AnythinkPage({
    required this.items,
    required this.page,
    required this.totalItems,
    required this.hasNextPage,
  });

  final List<T> items;
  final int page;
  final int totalItems;
  final bool hasNextPage;
}

/// Signs a user in to one Anythink project and calls its REST API as that user.
///
/// Every method that talks to the server throws only [AnythinkException].
class AnythinkClient {
  AnythinkClient({
    required this.apiUrl,
    required this.projectId,
    required this._store,
    http.Client? httpClient,
    this._now = DateTime.now,
  }) : _http = httpClient ?? http.Client();

  /// The project's own host, from "Technical details" in the dashboard.
  final Uri apiUrl;
  final String projectId;

  final SessionStore _store;
  final http.Client _http;
  final DateTime Function() _now;

  final _session = ValueNotifier<AnythinkSession?>(null);
  Future<AnythinkSession>? _refreshing;

  /// Goes up on every sign-in and sign-out, so work started for one user never
  /// finishes as another.
  int _login = 0;

  static const _timeout = Duration(seconds: 20);
  static const _refreshTimeout = Duration(minutes: 2);
  static const _refreshEarly = Duration(minutes: 1);

  /// Null while signed out.
  ValueListenable<AnythinkSession?> get session => _session;

  /// Loads the saved session. Works offline: nothing is checked with the
  /// server. A session that can't be read counts as signed out.
  Future<void> restore() async {
    try {
      _session.value = await _store.read();
    } on Object catch (error, stack) {
      _reportStorage('reading', error, stack);
    }
  }

  Future<void> register({
    required String firstName,
    required String lastName,
    required String email,
    required String password,
  }) async {
    final response = await _send(
      'POST',
      '/auth/v1/register',
      body: {
        'first_name': firstName,
        'last_name': lastName,
        'email': email,
        'password': password,
      },
    );
    _check(response);
  }

  Future<void> signIn({required String email, required String password}) async {
    final response = await _send(
      'POST',
      '/auth/v1/token',
      body: {'email': email, 'password': password},
    );
    final session = _readSession(response);
    _begin(session);
    await _save(session);
  }

  /// Signs out on this device even when the server can't be reached.
  Future<void> signOut() async {
    final session = _session.value;
    // Memory first, so a refresh that ends now sees that the user has left.
    _begin(null);
    await _save(null);
    if (session != null) await _revoke(session);
  }

  Future<AnythinkPage<T>> list<T>(
    String entity,
    T Function(Map<String, dynamic> json) fromJson, {
    int page = 1,
    int pageSize = 25,
    String sortBy = 'id',
    bool descending = false,
  }) async {
    final response = await _sendSignedIn(
      'GET',
      '/entities/$entity/items',
      query: {
        'page': '$page',
        'pageSize': '$pageSize',
        'sortBy': sortBy,
        'sortDirection': descending ? 'desc' : 'asc',
      },
    );
    return _read(
      response,
      (json) => AnythinkPage(
        items: [
          for (final item in json['items'] as List)
            fromJson(item as Map<String, dynamic>),
        ],
        page: json['page'] as int,
        totalItems: json['total_items'] as int,
        hasNextPage: json['has_next_page'] as bool,
      ),
    );
  }

  Future<T> create<T>(
    String entity,
    Map<String, dynamic> data,
    T Function(Map<String, dynamic> json) fromJson,
  ) async {
    final response = await _sendSignedIn(
      'POST',
      '/entities/$entity/items',
      body: data,
    );
    return _read(response, fromJson);
  }

  Future<http.Response> _sendSignedIn(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
  }) async {
    var session = _session.value ?? (throw const AnythinkSignedOut());
    final login = _login;
    if (!_now().isBefore(session.expiresAt.subtract(_refreshEarly))) {
      session = await _refresh(session);
    }

    Future<http.Response> send() => _send(
      method,
      path,
      query: query,
      body: body,
      accessToken: session.accessToken,
      changesData: method != 'GET',
    );

    final response = await send();
    if (response.statusCode != 401) return response;
    if (login != _login) throw const AnythinkSignedOut();

    // The phone's clock can be wrong, so refresh on a 401 as well. A 401 means
    // nothing was written, which makes one retry safe for a POST too.
    session = await _refresh(session);
    return send();
  }

  /// The docs say a refresh token works once. Calls that need one at the same
  /// moment share a single request, and a late call uses the new session.
  Future<AnythinkSession> _refresh(AnythinkSession stale) async {
    final current = _session.value;
    if (current == null) throw const AnythinkSignedOut();
    if (current.accessToken != stale.accessToken) return current;

    // The caller stops waiting after a while, but the refresh goes on: its
    // answer holds the only refresh token that still works.
    return (_refreshing ??= _startRefresh(stale)).timeout(
      _timeout,
      onTimeout: () => throw AnythinkOffline(TimeoutException(null, _timeout)),
    );
  }

  Future<AnythinkSession> _startRefresh(AnythinkSession stale) {
    late final Future<AnythinkSession> refresh;
    refresh = _requestRefresh(stale).whenComplete(() {
      if (identical(_refreshing, refresh)) _refreshing = null;
    });
    return refresh..ignore();
  }

  Future<AnythinkSession> _requestRefresh(AnythinkSession stale) async {
    final login = _login;
    // Being offline throws here and leaves the session alone.
    final response = await _send(
      'POST',
      '/auth/v1/refresh',
      body: {'token': stale.refreshToken},
      timeout: _refreshTimeout,
    );
    if (response.statusCode == 400 || response.statusCode == 401) {
      if (login == _login) {
        _begin(null);
        await _save(null);
      }
      throw const AnythinkSignedOut();
    }

    final renewed = _readSession(response);
    // Storage first: if the app is killed here, the next start has to find the
    // new refresh token.
    if (login == _login) await _save(renewed);
    if (login != _login) {
      // Signed out meanwhile. That revoked the old token, not this one.
      unawaited(_revoke(renewed));
      throw const AnythinkSignedOut();
    }
    return _session.value = renewed;
  }

  Future<void> _revoke(AnythinkSession session) async {
    try {
      await _send(
        'POST',
        '/auth/v1/logout',
        body: {'token': session.refreshToken},
      );
    } on AnythinkOffline {
      // The refresh token expires on its own.
    }
  }

  void _begin(AnythinkSession? session) {
    _login++;
    _refreshing = null;
    _session.value = session;
  }

  /// A failing Keychain costs the user a sign-in at the next start. It should
  /// not break the session they are using now.
  Future<void> _save(AnythinkSession? session) async {
    try {
      await _store.write(session);
    } on Object catch (error, stack) {
      _reportStorage('saving', error, stack);
    }
  }

  /// Reaches crash reporting through [FlutterError.onError].
  static void _reportStorage(String action, Object error, StackTrace stack) =>
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stack,
          library: 'anythink client',
          context: ErrorDescription('while $action the session'),
        ),
      );

  Future<http.Response> _send(
    String method,
    String path, {
    Map<String, String>? query,
    Map<String, dynamic>? body,
    String? accessToken,
    Duration timeout = _timeout,
    bool changesData = false,
  }) async {
    final request = http.Request(
      method,
      apiUrl.replace(path: '/org/$projectId$path', queryParameters: query),
    )..headers['Accept'] = 'application/json';
    if (accessToken != null) {
      request.headers['Authorization'] = 'Bearer $accessToken';
    }
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    try {
      return await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(timeout);
    } on Exception catch (error) {
      throw AnythinkOffline(error, mayHaveBeenSaved: changesData);
    }
  }

  static void _check(http.Response response) {
    if (response.statusCode < 200 || response.statusCode > 299) {
      throw AnythinkApiException.fromResponse(response);
    }
  }

  /// A web page from a hotel's Wi-Fi or a field with a new type should reach
  /// the app as an error it can show.
  static T _read<T>(
    http.Response response,
    T Function(Map<String, dynamic> json) convert,
  ) {
    _check(response);
    try {
      final json = jsonDecode(utf8.decode(response.bodyBytes));
      return convert(json as Map<String, dynamic>);
    } on Object catch (error, stack) {
      Error.throwWithStackTrace(AnythinkUnreadable(error), stack);
    }
  }

  AnythinkSession _readSession(http.Response response) => _read(
    response,
    (json) => AnythinkSession.fromTokenResponse(json, _now()),
  );
}
