import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:netflix_clone/core/watch_party/watch_party_config.dart';

class TopxxMovieItem {
  final String code;
  final String title;
  final String posterUrl;
  final String quality;
  final String duration;
  final String year;
  final List<String> genres;
  final String? fallbackStreamUrl;

  const TopxxMovieItem({
    required this.code,
    required this.title,
    required this.posterUrl,
    this.quality = '',
    this.duration = '',
    this.year = '',
    this.genres = const [],
    this.fallbackStreamUrl,
  });

  String get genreText => genres.take(2).join(' • ');

  String get subtitle {
    final parts = <String>[
      if (quality.isNotEmpty) quality,
      if (duration.isNotEmpty) duration,
    ];
    if (parts.isNotEmpty) return parts.join(' • ');
    return year;
  }
}

class TopxxMoviePage {
  final List<TopxxMovieItem> items;
  final int currentPage;
  final int lastPage;
  final bool hasMore;

  const TopxxMoviePage({
    required this.items,
    required this.currentPage,
    required this.lastPage,
    required this.hasMore,
  });
}

enum TopxxFilterKind { latest, genre, country }

class TopxxTaxonomyItem {
  final String code;
  final String name;
  final int moviesCount;
  final TopxxFilterKind kind;

  const TopxxTaxonomyItem({
    required this.code,
    required this.name,
    required this.moviesCount,
    required this.kind,
  });
}

class TopxxTaxonomies {
  final List<TopxxTaxonomyItem> genres;
  final List<TopxxTaxonomyItem> countries;

  const TopxxTaxonomies({
    required this.genres,
    required this.countries,
  });
}

enum AdultApiAdapterType { topxxV1, maccmsVod }

class AdultApiSource {
  final String id;
  final String name;
  final AdultApiAdapterType adapterType;
  final String baseUrl;
  final String hostOrigin;

  const AdultApiSource({
    required this.id,
    required this.name,
    required this.adapterType,
    required this.baseUrl,
    required this.hostOrigin,
  });
}

/// Client for Private 18+ movie APIs (TopXX VIP + MacCMS v10 sources).
class TopxxMovieService {
  static const List<AdultApiSource> builtinSources = [
    AdultApiSource(
      id: 'priv-topxx-default',
      name: 'TopXX VIP',
      adapterType: AdultApiAdapterType.topxxV1,
      baseUrl: 'https://topxx.vip/api/v1',
      hostOrigin: 'https://topxx.vip',
    ),
    AdultApiSource(
      id: 'priv-155api',
      name: '155API (JAV)',
      adapterType: AdultApiAdapterType.maccmsVod,
      baseUrl: 'https://155api.com/api.php/provide/vod',
      hostOrigin: 'https://155api.com',
    ),
    AdultApiSource(
      id: 'priv-lbapi9',
      name: 'LBAPI9 (345K+)',
      adapterType: AdultApiAdapterType.maccmsVod,
      baseUrl: 'https://lbapi9.com/api.php/provide/vod',
      hostOrigin: 'https://lbapi9.com',
    ),
    AdultApiSource(
      id: 'priv-danaizi',
      name: 'Danaizi (150K+)',
      adapterType: AdultApiAdapterType.maccmsVod,
      baseUrl: 'https://apidanaizi.com/api.php/provide/vod',
      hostOrigin: 'https://apidanaizi.com',
    ),
    AdultApiSource(
      id: 'priv-slapibf',
      name: 'Slapibf (270K+)',
      adapterType: AdultApiAdapterType.maccmsVod,
      baseUrl: 'https://slapibf.com/api.php/provide/vod',
      hostOrigin: 'https://slapibf.com',
    ),
  ];

  static List<AdultApiSource> _availableSources = List<AdultApiSource>.from(builtinSources);
  static AdultApiSource _activeSource = builtinSources.first;
  static String baseUrl = builtinSources.first.baseUrl;
  static String hostOrigin = builtinSources.first.hostOrigin;

  static List<AdultApiSource> get availableSources => List.unmodifiable(_availableSources);
  static AdultApiSource get activeSource => _activeSource;

  static AdultApiSource setActiveSource(String sourceId) {
    final idx = _availableSources.indexWhere((s) => s.id == sourceId);
    if (idx != -1) {
      _activeSource = _availableSources[idx];
      baseUrl = _activeSource.baseUrl;
      hostOrigin = _activeSource.hostOrigin;
    }
    return _activeSource;
  }

  static void setDynamicEndpoint({required String baseUrl, String? hostOrigin}) {
    final cleanBase = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (cleanBase.isEmpty) return;
    final isMacCms = cleanBase.toLowerCase().contains('provide/vod');
    String cleanOrigin = (hostOrigin ?? '').trim().replaceAll(RegExp(r'/+$'), '');
    if (cleanOrigin.isEmpty) {
      final parsed = Uri.tryParse(cleanBase);
      if (parsed != null && parsed.hasScheme && parsed.host.isNotEmpty) {
        cleanOrigin = parsed.origin;
      }
    }
    TopxxMovieService.baseUrl = cleanBase;
    if (cleanOrigin.isNotEmpty) {
      TopxxMovieService.hostOrigin = cleanOrigin;
    }
    // Keep existing builtin list and update matching entry if present
    final existingIdx = _availableSources.indexWhere(
      (s) => s.baseUrl.toLowerCase() == cleanBase.toLowerCase(),
    );
    if (existingIdx != -1) {
      _activeSource = _availableSources[existingIdx];
    } else {
      final dynamicSrc = AdultApiSource(
        id: 'priv-remote-default',
        name: isMacCms ? 'MacCMS' : 'TopXX VIP',
        adapterType: isMacCms ? AdultApiAdapterType.maccmsVod : AdultApiAdapterType.topxxV1,
        baseUrl: cleanBase,
        hostOrigin: cleanOrigin.isNotEmpty ? cleanOrigin : TopxxMovieService.hostOrigin,
      );
      _availableSources = [dynamicSrc, ...builtinSources];
      _activeSource = dynamicSrc;
    }
  }

  final Dio _dio;

  TopxxMovieService({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: 10000,
                receiveTimeout: 10000,
              ),
            );

  Future<List<TopxxMovieItem>> fetchMovies(
    String query, {
    int page = 1,
    int perPage = 20,
  }) async {
    final result = await fetchMoviesPage(query, page: page, perPage: perPage);
    return result.items;
  }

  static final Map<String, TopxxTaxonomies> _taxonomyCache = {};

  static const List<TopxxTaxonomyItem> _fallbackCountries = [
    TopxxTaxonomyItem(code: 'vietnam', name: 'Việt Nam', moviesCount: 0, kind: TopxxFilterKind.genre),
    TopxxTaxonomyItem(code: 'jp', name: 'Nhật Bản', moviesCount: 0, kind: TopxxFilterKind.country),
    TopxxTaxonomyItem(code: 'kr', name: 'Hàn Quốc', moviesCount: 0, kind: TopxxFilterKind.country),
    TopxxTaxonomyItem(code: 'cn', name: 'Trung Quốc', moviesCount: 0, kind: TopxxFilterKind.country),
    TopxxTaxonomyItem(code: 'us', name: 'Mỹ', moviesCount: 0, kind: TopxxFilterKind.country),
  ];

  static const List<TopxxTaxonomyItem> _fallbackGenres = [
    TopxxTaxonomyItem(code: 'babe', name: 'Gái xinh', moviesCount: 0, kind: TopxxFilterKind.genre),
    TopxxTaxonomyItem(code: 'pov', name: 'POV', moviesCount: 0, kind: TopxxFilterKind.genre),
    TopxxTaxonomyItem(code: 'ai', name: 'AI', moviesCount: 0, kind: TopxxFilterKind.genre),
    TopxxTaxonomyItem(code: '18-25', name: '18-25', moviesCount: 0, kind: TopxxFilterKind.genre),
    TopxxTaxonomyItem(code: 'pornstar', name: 'Ngôi sao', moviesCount: 0, kind: TopxxFilterKind.genre),
  ];

  Future<TopxxTaxonomies> fetchTaxonomies() async {
    final cacheKey = '${_activeSource.id}:$baseUrl';
    final cached = _taxonomyCache[cacheKey];
    if (cached != null) return cached;

    if (_activeSource.adapterType == AdultApiAdapterType.maccmsVod) {
      try {
        final resp = await _dio.get(
          '$baseUrl?ac=list&pg=1',
          options: Options(responseType: ResponseType.plain),
        );
        final body = _asMap(resp.data);
        final rows = body?['class'];
        final genres = <TopxxTaxonomyItem>[];
        if (rows is List) {
          for (final r in rows) {
            final m = _asMap(r);
            if (m == null) continue;
            final code = (m['type_id'] ?? '').toString().trim();
            final name = (m['type_name'] ?? '').toString().trim();
            if (code.isEmpty || name.isEmpty) continue;
            genres.add(
              TopxxTaxonomyItem(
                code: code,
                name: name,
                moviesCount: 1,
                kind: TopxxFilterKind.genre,
              ),
            );
          }
        }
        final finalRes = TopxxTaxonomies(genres: genres, countries: const []);
        _taxonomyCache[cacheKey] = finalRes;
        return finalRes;
      } catch (_) {
        return const TopxxTaxonomies(genres: [], countries: []);
      }
    }

    try {
      final results = await Future.wait([
        _dio.get('$baseUrl/genres'),
        _dio.get('$baseUrl/countries'),
      ]);
      List<TopxxTaxonomyItem> parseRows(dynamic rawResp, TopxxFilterKind kind) {
        final body = _asMap(rawResp);
        final rows = body?['data'];
        if (rows is! List) return [];
        final out = <TopxxTaxonomyItem>[];
        for (final r in rows) {
          final m = _asMap(r);
          if (m == null) continue;
          final code = (m['code'] ?? m['slug'] ?? '').toString().trim();
          final count = (m['movies_count'] as num?)?.toInt() ?? 0;
          if (code.isEmpty || count <= 0) continue;
          final trans = (m['translations'] is List ? m['translations'] : m['trans']) as List? ?? const [];
          String? viName;
          String? enName;
          for (final t in trans) {
            final tm = _asMap(t);
            if (tm == null) continue;
            final n = (tm['name'] ?? '').toString().trim();
            if (n.isEmpty) continue;
            if (tm['locale'] == 'vi') {
              viName = n;
              break;
            }
            enName ??= n;
          }
          final name = viName ?? enName ?? (m['name'] ?? code).toString().trim();
          if (name.isEmpty) continue;
          out.add(TopxxTaxonomyItem(code: code, name: name, moviesCount: count, kind: kind));
        }
        out.sort((a, b) => b.moviesCount.compareTo(a.moviesCount));
        return out;
      }

      final genres = parseRows(results[0].data, TopxxFilterKind.genre);
      final countries = parseRows(results[1].data, TopxxFilterKind.country);
      final finalRes = TopxxTaxonomies(
        genres: genres.isNotEmpty ? genres : _fallbackGenres,
        countries: countries.isNotEmpty ? countries : _fallbackCountries,
      );
      _taxonomyCache[cacheKey] = finalRes;
      return finalRes;
    } catch (_) {
      return const TopxxTaxonomies(
        genres: _fallbackGenres,
        countries: _fallbackCountries,
      );
    }
  }

  static String? _extractMacCmsStreamUrl(String rawPlayUrl) {
    final text = rawPlayUrl.trim();
    if (text.isEmpty) return null;
    final m3u8 = RegExp(r'https?://[^\s#$]+\.m3u8[^\s#$]*', caseSensitive: false)
        .firstMatch(text);
    if (m3u8 != null) return m3u8.group(0)?.trim();
    final mp4 = RegExp(r'https?://[^\s#$]+\.mp4[^\s#$]*', caseSensitive: false)
        .firstMatch(text);
    if (mp4 != null) return mp4.group(0)?.trim();
    final parts = text.split(r'$');
    final candidate = (parts.length > 1 ? parts[1] : parts[0]).split('#').first.trim();
    if (candidate.startsWith('http://') || candidate.startsWith('https://')) {
      return candidate;
    }
    return null;
  }

  Future<TopxxMoviePage> fetchMoviesPage(
    String query, {
    int page = 1,
    int perPage = 20,
    TopxxFilterKind filterKind = TopxxFilterKind.latest,
    String filterCode = '',
  }) async {
    final trimmed = query.trim();
    final safePage = page < 1 ? 1 : page;

    if (_activeSource.adapterType == AdultApiAdapterType.maccmsVod) {
      final params = <String, String>{
        'ac': 'detail',
        'pg': '$safePage',
      };
      if (trimmed.isNotEmpty) {
        params['wd'] = trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
      } else if (filterKind != TopxxFilterKind.latest && filterCode.trim().isNotEmpty) {
        params['t'] = filterCode.trim();
      }
      final uri = Uri.parse(baseUrl).replace(queryParameters: params);
      final resp = await _dio.getUri(
        uri,
        options: Options(responseType: ResponseType.plain),
      );
      final body = _asMap(resp.data);
      final rawItems = body?['list'];
      if (rawItems is! List) {
        return TopxxMoviePage(
          items: const [],
          currentPage: safePage,
          lastPage: safePage,
          hasMore: false,
        );
      }

      final items = <TopxxMovieItem>[];
      for (final raw in rawItems) {
        if (raw is! Map) continue;
        final map = Map<String, dynamic>.from(raw);
        final rawId = (map['vod_id'] ?? map['id'] ?? '').toString().trim();
        final title = (map['vod_name'] ?? map['name'] ?? '').toString().trim();
        if (rawId.isEmpty || title.isEmpty) continue;
        final streamUrl = _extractMacCmsStreamUrl((map['vod_play_url'] ?? '').toString());
        final posterUrl = _normalizePosterUrl([map['vod_pic'], map['poster_url']]);
        final typeName = (map['type_name'] ?? '').toString().trim();
        final quality = (map['vod_remarks'] ?? map['quality'] ?? 'HD').toString().trim();
        final duration = (map['vod_duration'] ?? map['time'] ?? '').toString().trim();
        final year = _extractYear(map['vod_time'] ?? map['vod_year']);

        items.add(
          TopxxMovieItem(
            code: '${_activeSource.id}:$rawId',
            title: title,
            posterUrl: posterUrl,
            quality: quality.isNotEmpty ? quality : 'HD',
            duration: duration,
            year: year,
            genres: typeName.isNotEmpty ? [typeName] : const [],
            fallbackStreamUrl: streamUrl,
          ),
        );
      }

      final currentPage = _asInt(body?['page']) ?? safePage;
      final lastPage = _asInt(body?['pagecount']) ??
          (items.length >= 20 ? currentPage + 1 : currentPage);
      final hasMore = items.isNotEmpty && currentPage < lastPage;
      return TopxxMoviePage(
        items: items,
        currentPage: currentPage,
        lastPage: lastPage,
        hasMore: hasMore,
      );
    }

    final String url;
    if (trimmed.isNotEmpty) {
      final safeQuery =
          trimmed.length > 100 ? trimmed.substring(0, 100) : trimmed;
      url =
          '$baseUrl/movies/search?q=${Uri.encodeQueryComponent(safeQuery)}&locale=vi&page=$safePage&per_page=$perPage';
    } else if (filterKind == TopxxFilterKind.genre && filterCode.trim().isNotEmpty) {
      url =
          '$baseUrl/genres/${Uri.encodeComponent(filterCode.trim())}/movies?page=$safePage&per_page=$perPage';
    } else if (filterKind == TopxxFilterKind.country && filterCode.trim().isNotEmpty) {
      url =
          '$baseUrl/countries/${Uri.encodeComponent(filterCode.trim())}/movies?page=$safePage&per_page=$perPage';
    } else {
      url = '$baseUrl/movies/latest?page=$safePage&per_page=$perPage';
    }

    final resp = await _dio.get(url);
    final body = _asMap(resp.data);
    final rawItems = body?['data'];
    if (rawItems is! List) {
      return TopxxMoviePage(
        items: const [],
        currentPage: safePage,
        lastPage: safePage,
        hasMore: false,
      );
    }

    final items = <TopxxMovieItem>[];
    for (final raw in rawItems) {
      if (raw is! Map) continue;
      final map = Map<String, dynamic>.from(raw);
      final code = (map['code'] ?? '').toString().trim();
      if (code.isEmpty) continue;

      final title = _extractTitle(map['trans'], fallback: code);
      // Prefer landscape thumbnail/backdrop/poster for 16:10 card layout, fallback to poster.
      final posterUrl = _normalizePosterUrl([
        map['poster'],
        map['thumbnail'],
        map['backdrop'],
      ]);
      final quality = (map['quality'] ?? '').toString().trim();
      final duration = (map['duration'] ?? '').toString().trim();
      final year = _extractYear(map['publish_at']);
      final genres = _extractGenres(map['genres']);
      final fallbackStreamUrl = _extractFirstSourceLink(map['sources']);

      items.add(
        TopxxMovieItem(
          code: code,
          title: title,
          posterUrl: posterUrl,
          quality: quality,
          duration: duration,
          year: year,
          genres: genres,
          fallbackStreamUrl: fallbackStreamUrl,
        ),
      );
    }

    final meta = _asMap(body?['meta']);
    final currentPage = _asInt(meta?['current_page']) ?? safePage;
    final lastPage = _asInt(meta?['last_page']) ??
        (items.length >= perPage ? currentPage + 1 : currentPage);
    final hasMore = items.isNotEmpty && currentPage < lastPage;

    return TopxxMoviePage(
      items: items,
      currentPage: currentPage,
      lastPage: lastPage,
      hasMore: hasMore,
    );
  }

  /// Fetches `/movies/{code}` to obtain a fresh embed URL, then resolves the
  /// underlying direct `.mp4`/`.m3u8` stream via WatchPartyServer so Watch Party
  /// can synchronize second-by-second. Falls back to the embed URL if needed.
  Future<String?> resolveStreamUrl(
    String code, {
    String? fallbackUrl,
  }) async {
    final directFallback = fallbackUrl?.trim() ?? '';
    if (directFallback.isNotEmpty &&
        RegExp(r'\.(m3u8|mp4)(\?|$|#)', caseSensitive: false).hasMatch(directFallback)) {
      return directFallback;
    }

    if (_activeSource.adapterType == AdultApiAdapterType.maccmsVod) {
      if (directFallback.isNotEmpty) return directFallback;
      final cleanCode = code.trim();
      final rawId = cleanCode.contains(':') ? cleanCode.split(':').sublist(1).join(':') : cleanCode;
      if (rawId.isEmpty) return null;
      try {
        final uri = Uri.parse(baseUrl).replace(queryParameters: {'ac': 'detail', 'ids': rawId});
        final resp = await _dio.getUri(
          uri,
          options: Options(responseType: ResponseType.plain),
        );
        final body = _asMap(resp.data);
        final rawItems = body?['list'];
        if (rawItems is List && rawItems.isNotEmpty && rawItems.first is Map) {
          final first = Map<String, dynamic>.from(rawItems.first as Map);
          return _extractMacCmsStreamUrl((first['vod_play_url'] ?? '').toString());
        }
      } catch (_) {}
      return null;
    }

    String? embedUrl;
    final cleanCode = code.trim();
    if (cleanCode.isNotEmpty) {
      try {
        final resp = await _dio.get(
          '$baseUrl/movies/${Uri.encodeComponent(cleanCode)}',
        );
        final body = _asMap(resp.data);
        if (body != null) {
          final topLevel = _extractFirstSourceLink(body['sources']);
          if (topLevel != null && topLevel.isNotEmpty) {
            embedUrl = topLevel;
          } else {
            final dataMap = _asMap(body['data']);
            final nested = _extractFirstSourceLink(dataMap?['sources']);
            if (nested != null && nested.isNotEmpty) {
              embedUrl = nested;
            }
          }
        }
      } catch (_) {}
    }

    embedUrl ??= fallbackUrl?.trim();
    if (embedUrl == null || embedUrl.isEmpty) return null;

    try {
      final serverBase = WatchPartyConfig.serverUrl.replaceFirst(RegExp(r'/+$'), '');
      final resolveResp = await _dio.get(
        '$serverBase/api/topxx/resolve-stream',
        queryParameters: {'url': embedUrl},
      );
      final map = _asMap(resolveResp.data);
      final direct = (map?['streamUrl'] ?? '').toString().trim();
      if (direct.isNotEmpty) {
        return direct;
      }
    } catch (_) {}

    return embedUrl;
  }

  static Map<String, dynamic>? _asMap(dynamic raw) {
    if (raw is Map) {
      return Map<String, dynamic>.from(raw);
    }
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return Map<String, dynamic>.from(decoded);
        }
      } catch (_) {}
    }
    return null;
  }

  static int? _asInt(dynamic raw) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    if (raw is String) return int.tryParse(raw.trim());
    return null;
  }

  static String _extractTitle(dynamic rawTrans, {required String fallback}) {
    if (rawTrans is List) {
      String? firstNonEmpty;
      for (final item in rawTrans) {
        if (item is! Map) continue;
        final locale = (item['locale'] ?? '').toString().trim().toLowerCase();
        final title = (item['title'] ?? '').toString().trim();
        if (title.isEmpty) continue;
        if (locale == 'vi') return title;
        firstNonEmpty ??= title;
      }
      if (firstNonEmpty != null && firstNonEmpty.isNotEmpty) {
        return firstNonEmpty;
      }
    }
    return fallback;
  }

  static List<String> _extractGenres(dynamic rawGenres) {
    if (rawGenres is! List) return const [];
    final out = <String>[];
    for (final g in rawGenres) {
      if (g is! Map) continue;
      final trans = g['trans'];
      String? name;
      if (trans is List) {
        String? firstNonEmpty;
        for (final t in trans) {
          if (t is! Map) continue;
          final locale = (t['locale'] ?? '').toString().trim().toLowerCase();
          final n = (t['name'] ?? '').toString().trim();
          if (n.isEmpty) continue;
          if (locale == 'vi') {
            name = n;
            break;
          }
          firstNonEmpty ??= n;
        }
        name ??= firstNonEmpty;
      } else {
        final direct = (g['name'] ?? '').toString().trim();
        if (direct.isNotEmpty) name = direct;
      }
      if (name != null && name.isNotEmpty && !out.contains(name)) {
        out.add(name);
      }
    }
    return out;
  }

  static String _normalizePosterUrl(List<dynamic> candidates) {
    for (final raw in candidates) {
      final value = (raw ?? '').toString().trim();
      if (value.isEmpty) continue;
      if (value.startsWith('http://') || value.startsWith('https://')) {
        return value;
      }
      if (value.startsWith('/')) {
        return '$hostOrigin$value';
      }
      return '$hostOrigin/$value';
    }
    return '';
  }

  static String _extractYear(dynamic publishAt) {
    final s = (publishAt ?? '').toString().trim();
    if (s.length >= 4) {
      final prefix = s.substring(0, 4);
      if (int.tryParse(prefix) != null) return prefix;
    }
    return '';
  }

  static String? _extractFirstSourceLink(dynamic rawSources) {
    if (rawSources is! List) return null;
    for (final item in rawSources) {
      if (item is! Map) continue;
      final link = (item['link'] ?? '').toString().trim();
      if (link.isNotEmpty) return link;
    }
    return null;
  }
}
