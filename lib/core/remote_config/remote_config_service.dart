import 'package:dio/dio.dart';
import 'package:netflix_clone/core/strings.dart';
import 'package:netflix_clone/core/watch_party/watch_party_config.dart';
import 'package:netflix_clone/infrastructure/watch_party/topxx_movie_service.dart';

class RemoteMovieApiInfo {
  final String id;
  final String name;
  final String scope;
  final String baseUrl;
  final String imageCdnUrl;
  final bool isDefault;

  const RemoteMovieApiInfo({
    required this.id,
    required this.name,
    required this.scope,
    required this.baseUrl,
    required this.imageCdnUrl,
    required this.isDefault,
  });

  factory RemoteMovieApiInfo.fromJson(Map<String, dynamic> json) {
    return RemoteMovieApiInfo(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      scope: (json['scope'] ?? 'PUBLIC').toString(),
      baseUrl: (json['baseUrl'] ?? '').toString().replaceAll(RegExp(r'/+$'), ''),
      imageCdnUrl: (json['imageCdnUrl'] ?? '').toString(),
      isDefault: json['isDefault'] == true,
    );
  }
}

/// Fetches dynamic Movie APIs (Public & isolated Private 18+) and Remote Config
/// from WatchPartyServer Admin Control Plane.
class RemoteConfigService {
  RemoteConfigService._();

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: 4500,
      receiveTimeout: 4500,
    ),
  );

  static List<RemoteMovieApiInfo> _publicApis = const [];
  static bool privateAdultEnabled = true;
  static bool maintenanceMode = false;
  static String? announcementMessage;

  static List<RemoteMovieApiInfo> get publicApis => _publicApis;

  /// Non-blocking startup sync: updates [kBaseUrl] to the active default Public API.
  static Future<void> bootstrap() async {
    try {
      final server = WatchPartyConfig.serverUrl.replaceAll(RegExp(r'/+$'), '');
      final resp = await _dio.get('$server/api/config/bootstrap');
      final data = resp.data;
      if (data is! Map) return;

      maintenanceMode = data['maintenanceMode'] == true;
      final features = data['features'];
      if (features is Map) {
        privateAdultEnabled = features['privateAdultEnabled'] != false;
      }
      final ann = data['announcement'];
      if (ann is Map && ann['enabled'] == true) {
        announcementMessage = (ann['message'] ?? '').toString().trim();
      }

      final rawApis = data['movieApis'];
      if (rawApis is List && rawApis.isNotEmpty) {
        final parsed = rawApis
            .whereType<Map>()
            .map((e) => RemoteMovieApiInfo.fromJson(Map<String, dynamic>.from(e)))
            .where((a) => a.baseUrl.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          _publicApis = parsed;
          final preferred = parsed.firstWhere(
            (a) => a.isDefault,
            orElse: () => parsed.first,
          );
          kBaseUrl = preferred.baseUrl;
        }
      }
    } catch (_) {
      // Safe fallback: keep default kBaseUrl so app always boots cleanly
    }
  }

  /// Fetches Private 18+ API config ONLY when inside a valid PRIVATE Watch Party room.
  static Future<void> syncPrivateAdultApiForRoom(String roomId) async {
    final cleanRoomId = roomId.trim().toUpperCase();
    if (cleanRoomId.isEmpty) return;
    try {
      final server = WatchPartyConfig.serverUrl.replaceAll(RegExp(r'/+$'), '');
      final resp = await _dio.get(
        '$server/api/config/movie-apis/private',
        queryParameters: {'roomId': cleanRoomId},
      );
      final data = resp.data;
      if (data is! Map) return;
      final rawApis = data['apis'];
      if (rawApis is List && rawApis.isNotEmpty) {
        final parsed = rawApis
            .whereType<Map>()
            .map((e) => RemoteMovieApiInfo.fromJson(Map<String, dynamic>.from(e)))
            .where((a) => a.baseUrl.isNotEmpty)
            .toList();
        if (parsed.isNotEmpty) {
          final preferred = parsed.firstWhere(
            (a) => a.isDefault,
            orElse: () => parsed.first,
          );
          TopxxMovieService.setDynamicEndpoint(
            baseUrl: preferred.baseUrl,
            hostOrigin: preferred.imageCdnUrl.isNotEmpty
                ? preferred.imageCdnUrl
                : Uri.tryParse(preferred.baseUrl)?.origin,
          );
        }
      }
    } catch (_) {
      // Keep default TopXX endpoint on error
    }
  }
}
