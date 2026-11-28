/// A paired Alice server. The device token is the credential; it lives in the
/// Android Keystore (see `auth/server_store.dart`), never in shared prefs.
class ServerConfig {
  const ServerConfig({
    required this.id,
    required this.name,
    required this.host,
    required this.port,
    required this.token,
    this.tls = false,
    this.profile = '',
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String token;
  final bool tls;
  final String profile;

  Uri get httpBase => Uri(
        scheme: tls ? 'https' : 'http',
        host: host,
        port: port,
      );

  Uri get websocketUri => Uri(
        scheme: tls ? 'wss' : 'ws',
        host: host,
        port: port,
        path: '/api/ws',
        queryParameters: {'token': token},
      );

  String get label => name.trim().isNotEmpty ? name.trim() : '$host:$port';

  ServerConfig copyWith(
          {String? name, String? token, String? profile, bool? tls}) =>
      ServerConfig(
        id: id,
        name: name ?? this.name,
        host: host,
        port: port,
        token: token ?? this.token,
        tls: tls ?? this.tls,
        profile: profile ?? this.profile,
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'token': token,
        'tls': tls,
        'profile': profile,
      };

  factory ServerConfig.fromJson(Map<String, dynamic> json) => ServerConfig(
        id: (json['id'] ?? '').toString(),
        name: (json['name'] ?? '').toString(),
        host: (json['host'] ?? '').toString(),
        port: (json['port'] as num?)?.toInt() ?? 9119,
        token: (json['token'] ?? '').toString(),
        tls: json['tls'] == true,
        profile: (json['profile'] ?? '').toString(),
      );
}
