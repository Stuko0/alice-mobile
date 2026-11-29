import 'dart:convert';

import 'package:http/http.dart' as http;

import '../net/server_config.dart';
import 'pairing_errors.dart';

class PairingException implements Exception {
  const PairingException(this.message);

  final String message;

  @override
  String toString() => message;
}

class DeviceInfo {
  const DeviceInfo(
      {required this.id, required this.name, required this.scopes});

  final String id;
  final String name;
  final List<String> scopes;
}

/// Exchanges a pairing code for a device token and inspects/revokes devices.
class PairingService {
  PairingService(this._http);

  final http.Client _http;

  Future<ServerConfig> redeem({
    required String host,
    required int port,
    required String code,
    required String deviceName,
    bool tls = false,
    String profile = '',
  }) async {
    final uri = Uri(
      scheme: tls ? 'https' : 'http',
      host: host,
      port: port,
      path: '/api/pair',
    );
    late http.Response response;
    try {
      response = await _http
          .post(
            uri,
            headers: {'content-type': 'application/json'},
            body: jsonEncode({
              'code': code.trim().toUpperCase(),
              'device_name': deviceName.trim().isEmpty
                  ? 'Alice Mobile'
                  : deviceName.trim(),
              'scopes': ['read', 'prompt', 'approve'],
            }),
          )
          .timeout(const Duration(seconds: 20));
    } catch (error) {
      throw PairingException(
        pairingFailureMessage(host: host, port: port, error: error),
      );
    }
    if (response.statusCode == 429) {
      throw const PairingException(
          'Too many attempts. Wait 5 minutes and try again.');
    }
    if (response.statusCode != 200) {
      throw PairingException(_errorFrom(response));
    }
    final body = jsonDecode(response.body);
    if (body is! Map) {
      throw const PairingException('Unexpected pairing response.');
    }
    final token = (body['device_token'] ?? '').toString();
    if (token.isEmpty) {
      throw const PairingException('The server returned no device token.');
    }
    return ServerConfig(
      id: (body['device_id'] ?? 'dev_unknown').toString(),
      name: deviceName.trim().isEmpty ? '$host:$port' : deviceName.trim(),
      host: host,
      port: port,
      token: token,
      tls: tls,
      profile: (body['profile'] ?? profile).toString(),
    );
  }

  Future<DeviceInfo?> me(ServerConfig server) async {
    final response = await _get(server, '/api/pair/me');
    if (response.statusCode != 200) {
      return null;
    }
    final body = jsonDecode(response.body);
    final device = body is Map ? body['device'] : null;
    if (device is! Map) {
      return null;
    }
    return DeviceInfo(
      id: (device['id'] ?? '').toString(),
      name: (device['name'] ?? '').toString(),
      scopes: (device['scopes'] is List)
          ? (device['scopes'] as List).map((e) => e.toString()).toList()
          : const [],
    );
  }

  Future<bool> revoke(ServerConfig server) async {
    final response = await _get(server, '/api/pair/revoke', post: true);
    return response.statusCode == 200;
  }

  Future<http.Response> _get(ServerConfig server, String path,
      {bool post = false}) {
    final uri = server.httpBase.replace(path: path);
    final headers = {'Authorization': 'Bearer ${server.token}'};
    return (post
            ? _http.post(uri, headers: headers)
            : _http.get(uri, headers: headers))
        .timeout(const Duration(seconds: 15));
  }

  String _errorFrom(http.Response response) {
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map && decoded['error'] != null) {
        return decoded['error'].toString();
      }
    } catch (_) {}
    return 'Pairing failed (${response.statusCode}).';
  }
}
