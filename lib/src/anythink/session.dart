import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

class AnythinkSession {
  const AnythinkSession({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  factory AnythinkSession.fromTokenResponse(
    Map<String, dynamic> json,
    DateTime now,
  ) => AnythinkSession(
    accessToken: json['access_token'] as String,
    refreshToken: json['refresh_token'] as String,
    expiresAt: now.add(Duration(seconds: json['expires_in'] as int)),
  );

  factory AnythinkSession.fromJson(Map<String, dynamic> json) =>
      AnythinkSession(
        accessToken: json['access_token'] as String,
        refreshToken: json['refresh_token'] as String,
        expiresAt: DateTime.parse(json['expires_at'] as String),
      );

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  Map<String, dynamic> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'expires_at': expiresAt.toUtc().toIso8601String(),
  };
}

abstract interface class SessionStore {
  Future<AnythinkSession?> read();
  Future<void> write(AnythinkSession? session);
}

/// Keychain on iOS, Keystore-backed storage on Android.
class SecureSessionStore implements SessionStore {
  SecureSessionStore(this._key);

  final String _key;

  // Readable after the first unlock, so a push can wake the app on a locked
  // phone. Never copied to a new phone: two phones can't share a refresh token
  // that works once.
  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );

  @override
  Future<AnythinkSession?> read() async {
    final saved = await _storage.read(key: _key);
    if (saved == null) return null;
    return AnythinkSession.fromJson(jsonDecode(saved) as Map<String, dynamic>);
  }

  @override
  Future<void> write(AnythinkSession? session) => session == null
      ? _storage.delete(key: _key)
      : _storage.write(key: _key, value: jsonEncode(session));
}
