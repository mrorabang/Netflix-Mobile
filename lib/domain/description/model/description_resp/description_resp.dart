import 'package:json_annotation/json_annotation.dart';
import 'package:netflix_clone/infrastructure/tmdb/tmdb_4k_service.dart';
import '../../../../core/constants.dart';

part 'description_resp.g.dart';

class EpisodeItemModel {
  final String name;
  final String slug;
  final String filename;
  final String linkEmbed;
  final String linkM3u8;

  EpisodeItemModel({
    required this.name,
    required this.slug,
    required this.filename,
    required this.linkEmbed,
    this.linkM3u8 = '',
  });

  String get streamUrl => linkM3u8.isNotEmpty ? linkM3u8 : linkEmbed;

  factory EpisodeItemModel.fromJson(Map<String, dynamic> json) {
    final m3u8 = (json['link_m3u8'] ?? '').toString().trim();
    String link = (json['link_embed'] ?? '').toString().trim();
    if (link.isEmpty) {
      link = m3u8;
    }
    return EpisodeItemModel(
      name: (json['name'] ?? 'Full').toString().trim(),
      slug: (json['slug'] ?? '').toString().trim(),
      filename: (json['filename'] ?? '').toString().trim(),
      linkEmbed: link,
      linkM3u8: m3u8,
    );
  }
}

@JsonSerializable()
class DescriptionResp {
  bool? adult;
  @JsonKey(name: 'backdrop_path')
  String? backdropPath;

  int? budget;

  String? homepage;
  int? id;
  @JsonKey(name: 'imdb_id')
  String? imdbId;
  @JsonKey(name: 'original_language')
  String? originalLanguage;
  @JsonKey(name: 'original_title')
  String? originalTitle;
  String? overview;
  double? popularity;
  @JsonKey(name: 'poster_path')
  String? posterPath;
  @JsonKey(name: 'release_date')
  String? releaseDate;
  int? revenue;
  int? runtime;

  String? status;
  String? tagline;
  String? title;
  bool? video;
  @JsonKey(name: 'vote_average')
  double? voteAverage;
  @JsonKey(name: 'vote_count')
  int? voteCount;

  @JsonKey(ignore: true)
  List<EpisodeItemModel> episodeList;

  DescriptionResp({
    this.adult,
    this.backdropPath,
    this.budget,
    this.homepage,
    this.id,
    this.imdbId,
    this.originalLanguage,
    this.originalTitle,
    this.overview,
    this.popularity,
    this.posterPath,
    this.releaseDate,
    this.revenue,
    this.runtime,
    this.status,
    this.tagline,
    this.title,
    this.video,
    this.voteAverage,
    this.voteCount,
    this.episodeList = const [],
  });

  factory DescriptionResp.fromJson(Map<String, dynamic> json) {
    return _$DescriptionRespFromJson(json);
  }

  factory DescriptionResp.fromApiJson(Map<String, dynamic> json) {
    final rawData = json['data'] is Map ? Map<String, dynamic>.from(json['data'] as Map) : null;
    final rawMovie = json['movie'] is Map
        ? Map<String, dynamic>.from(json['movie'] as Map)
        : (rawData?['item'] is Map ? Map<String, dynamic>.from(rawData!['item'] as Map) : <String, dynamic>{});
    final movie = rawMovie;
    if (movie.isNotEmpty) {
      try {
        Tmdb4kService.registerFromApiJson(movie);
      } catch (_) {}
    }
    final episodesRaw = (json['episodes'] is List ? json['episodes'] as List : null) ??
        (rawData?['episodes'] is List ? rawData!['episodes'] as List : null) ??
        (movie['episodes'] is List ? movie['episodes'] as List : null) ??
        const [];
    List<EpisodeItemModel> epList = [];

    // Search all servers to find one that has episodes with links
    for (final srv in episodesRaw) {
      if (srv is Map) {
        final srvMap = Map<String, dynamic>.from(srv);
        final serverData = srvMap['server_data'] is List ? srvMap['server_data'] as List : const [];
        final items = serverData
            .whereType<Map>()
            .map((e) => EpisodeItemModel.fromJson(Map<String, dynamic>.from(e)))
            .where((ep) => ep.linkEmbed.isNotEmpty || ep.linkM3u8.isNotEmpty)
            .toList();
        if (items.isNotEmpty) {
          epList = items;
          break;
        }
      }
    }

    // If still empty, check for trailer_url
    final trailer = (movie['trailer_url'] ?? '').toString().trim();
    if (epList.isEmpty && trailer.isNotEmpty) {
      epList.add(EpisodeItemModel(
        name: 'Trailer',
        slug: 'trailer',
        filename: 'Trailer',
        linkEmbed: trailer,
      ));
    }

    // Clean HTML from overview
    String rawContent = (movie['content'] ?? '').toString().trim();
    rawContent = rawContent
        .replaceAll(RegExp(r'<[^>]*>'), ' ')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();

    final cdn = (json['APP_DOMAIN_CDN_IMAGE'] ?? rawData?['APP_DOMAIN_CDN_IMAGE'])?.toString() ??
        (movie['poster_url']?.toString().startsWith('http') == true
            ? null
            : 'https://phimimg.com');

    final poster = resolveImageUrl(movie['poster_url'], movie['thumb_url'], cdn);
    final tmdbRaw = movie['tmdb'];
    final double? vote = tmdbRaw is Map
        ? double.tryParse(tmdbRaw['vote_average']?.toString() ?? '')
        : null;

    final quality = (movie['quality'] ?? 'HD').toString().trim();
    final lang = (movie['lang'] ?? 'Vietsub').toString().trim();
    String time = (movie['time'] ?? '').toString().trim();
    if (time.isNotEmpty && !time.contains('phút') && !time.endsWith('m')) {
      time = '${time}m';
    }
    final statusStr = [quality, lang, time].where((s) => s.isNotEmpty).join(' • ');

    return DescriptionResp(
      id: 0,
      title: (movie['name'] ?? movie['title'] ?? '').toString().trim(),
      originalTitle: (movie['origin_name'] ?? '').toString().trim(),
      overview: rawContent,
      posterPath: poster,
      backdropPath: poster,
      releaseDate: movie['year']?.toString() ?? '',
      status: statusStr,
      voteAverage: vote ?? 8.5,
      episodeList: epList,
    );
  }

  Map<String, dynamic> toJson() => _$DescriptionRespToJson(this);
}
