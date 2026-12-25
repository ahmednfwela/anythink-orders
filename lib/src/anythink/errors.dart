import 'dart:convert';

import 'package:http/http.dart' as http;

/// Everything the client throws.
sealed class AnythinkException implements Exception {
  const AnythinkException(this.message, [this.cause]);

  /// Safe to show to the person using the app.
  final String message;

  /// The original error, for logs.
  final Object? cause;

  @override
  String toString() =>
      cause == null ? '$runtimeType: $message' : '$runtimeType: $cause';
}

/// No answer from the server. The session is kept.
final class AnythinkOffline extends AnythinkException {
  const AnythinkOffline(Object cause, {this.mayHaveBeenSaved = false})
    : super(
        mayHaveBeenSaved
            ? 'No answer from the server. This may have been saved, so check '
                  'before you try again.'
            : "Can't reach the server. Check your connection and try again.",
        cause,
      );

  /// True when the request could have changed data before the answer was lost.
  /// Sending it again could create a second record.
  final bool mayHaveBeenSaved;
}

/// The user has to sign in again.
final class AnythinkSignedOut extends AnythinkException {
  const AnythinkSignedOut()
    : super('Your session ended. Please sign in again.');
}

/// The server answered with something that isn't the expected JSON.
final class AnythinkUnreadable extends AnythinkException {
  const AnythinkUnreadable(Object cause)
    : super("The server sent an answer this app can't read.", cause);
}

/// The server answered with an error status.
final class AnythinkApiException extends AnythinkException {
  const AnythinkApiException(
    this.statusCode,
    super.message, {
    this.fieldErrors = const {},
    this.traceId,
  });

  /// Error bodies are plain text ("Invalid email or password"), JSON with
  /// `errors`, `message`, `error` or `title`, or empty.
  factory AnythinkApiException.fromResponse(http.Response response) {
    final status = response.statusCode;
    final body = utf8.decode(response.bodyBytes, allowMalformed: true).trim();
    // A load balancer answers with a web page.
    if (body.isEmpty || body.startsWith('<')) {
      return AnythinkApiException(status, _fallback(status));
    }

    final Object? json;
    try {
      json = jsonDecode(body);
    } on FormatException {
      return AnythinkApiException(status, body);
    }
    if (json is! Map<String, dynamic>) {
      return AnythinkApiException(status, _text(json) ?? _fallback(status));
    }

    final fields = <String, List<String>>{
      if (json['errors'] case final Map<String, dynamic> errors)
        for (final MapEntry(:key, :value) in errors.entries)
          key: [if (value is List) ...value.map((e) => '$e') else '$value'],
    };
    return AnythinkApiException(
      status,
      fields.values.expand((messages) => messages).firstOrNull ??
          _text(json['message']) ??
          _text(json['error']) ??
          _text(json['title']) ??
          _fallback(status),
      fieldErrors: fields,
      traceId: _text(json['traceId']),
    );
  }

  final int statusCode;
  final Map<String, List<String>> fieldErrors;

  /// Worth logging: Anythink support asks for it.
  final String? traceId;

  @override
  String toString() =>
      'AnythinkApiException: $statusCode $message'
      '${traceId == null ? '' : ' (trace $traceId)'}';

  static String? _text(Object? value) => value is String ? value : null;

  static String _fallback(int status) => switch (status) {
    401 => 'Please sign in.',
    403 => "Your account isn't allowed to do that.",
    404 => 'Not found.',
    _ => 'Something went wrong ($status).',
  };
}
