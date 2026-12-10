import 'dart:convert';
import 'dart:developer';

import 'package:dio/dio.dart';
import 'package:injectable/injectable.dart';
import 'package:netflix_clone/domain/core/api_end_points.dart';
import 'package:netflix_clone/domain/core/failures/main_failure.dart';
import 'package:dartz/dartz.dart';
import 'package:netflix_clone/domain/description/model/description_resp/description_resp.dart';
import 'package:netflix_clone/infrastructure/tmdb/tmdb_4k_service.dart';
import '../../domain/description/description_service.dart';

@LazySingleton(as: DescriptionService)
class DescriptionMovie implements DescriptionService {
  final Dio _dio = Dio(BaseOptions(
    connectTimeout: 10000,
    receiveTimeout: 12000,
  ));

  Future<void> _tryEnrichWithTmdb4k(String cleanId, DescriptionResp target) async {
    try {
      final tmdb4k = await Tmdb4kService.fetch4kForSlug(
        cleanId,
        fallbackTitle: target.originalTitle?.isNotEmpty == true
            ? target.originalTitle
            : target.title,
      ).timeout(const Duration(milliseconds: 1800), onTimeout: () => null);
      if (tmdb4k != null) {
        target.backdropPath = tmdb4k.backdrop4kUrl ?? target.backdropPath;
        target.posterPath =
            tmdb4k.backdrop4kUrl ?? tmdb4k.poster4kUrl ?? target.posterPath;
      }
    } catch (_) {
      // Không bao giờ để lỗi TMDB làm hỏng trang chi tiết phim
    }
  }

  @override
  Future<Either<MainFailure, DescriptionResp>> getMovieDescription(
      {required String id}) async {
    final rawId = id.trim().replaceAll(RegExp(r'^/+|/+$'), '');
    final cleanId = rawId.replaceAll(' ', '-').toLowerCase();

    if (cleanId.isEmpty) {
      return const Left(MainFailure.clientFailure());
    }

    final endpoints = <String>{
      'https://phimapi.com/phim/$cleanId',
      '${ApiEndPoints.movieDetail}$cleanId',
      'https://ophim1.com/v1/api/phim/$cleanId',
      'https://ophim1.com/phim/$cleanId',
    }.toList();

    DescriptionResp? candidateResp;

    for (final url in endpoints) {
      try {
        final response = await _dio.get(url);
        if (response.statusCode == 200 || response.statusCode == 201) {
          dynamic raw = response.data;
          if (raw is String) {
            try {
              raw = jsonDecode(raw);
            } catch (_) {
              continue;
            }
          }
          if (raw is Map) {
            final data = Map<String, dynamic>.from(raw);
            final hasPayload = data['movie'] is Map ||
                (data['data'] is Map && (data['data'] as Map)['item'] is Map);
            if (hasPayload || data['status'] == true || data['status'] == 'success') {
              final result = DescriptionResp.fromApiJson(data);
              if (result.title != null && result.title!.isNotEmpty) {
                if (result.episodeList.isNotEmpty) {
                  await _tryEnrichWithTmdb4k(cleanId, result);
                  return Right(result);
                }
                candidateResp ??= result;
              }
            }
          }
        }
      } catch (e) {
        log("Detail fetch error for $url: $e");
      }
    }

    if (candidateResp != null) {
      await _tryEnrichWithTmdb4k(cleanId, candidateResp);
      return Right(candidateResp);
    }
    return const Left(MainFailure.serverFailure());
  }
}
