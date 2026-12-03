import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'convex_types.dart';

/// One-shot calls to the Convex HTTP API (`/api/query`, `/api/mutation`).
/// Each call is its own HTTPS request with a timeout. It does not use the
/// websocket, so a dead socket cannot hang it. Any failure (timeout, no
/// network, non-200, bad JSON, error status) throws [ConvexCallException].
class ConvexHttp {
  ConvexHttp({
    required this.url,
    required http.Client client,
    this.timeout = const Duration(seconds: 8),
  }) : _client = client;

  /// The deployment URL, such as `https://<name>.convex.cloud`.
  final String url;
  final Duration timeout;
  final http.Client _client;

  Future<Object?> query(String path, Map<String, dynamic> args) =>
      _call('query', path, args);

  Future<Object?> mutation(String path, Map<String, dynamic> args) =>
      _call('mutation', path, args);

  Future<Object?> _call(
      String kind, String path, Map<String, dynamic> args) async {
    final String base = url.trim().replaceAll(RegExp(r'/+$'), '');
    try {
      final http.Response r = await _client
          .post(
            Uri.parse('$base/api/$kind'),
            headers: const <String, String>{'Content-Type': 'application/json'},
            body: jsonEncode(<String, dynamic>{
              'path': path,
              'args': args,
              'format': 'json'
            }),
          )
          .timeout(timeout);
      if (r.statusCode != 200) {
        throw const ConvexCallException(
            'The server could not finish that. The app will try again.');
      }
      final Object? body = jsonDecode(utf8.decode(r.bodyBytes));
      if (body is! Map) {
        throw const ConvexCallException(
            'The server sent an answer the app does not understand.');
      }
      if (body['status'] == 'success') {
        return body['value'];
      }
      throw ConvexCallException.fromData(body['errorData']);
    } on TimeoutException {
      throw const ConvexCallException.unreachable();
    } on SocketException {
      throw const ConvexCallException.unreachable();
    } on http.ClientException {
      throw const ConvexCallException.unreachable();
    } on FormatException {
      throw const ConvexCallException(
          'The server sent an answer the app does not understand.');
    }
  }
}
