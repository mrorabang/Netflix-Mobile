import 'package:netflix_clone/core/strings.dart';

class ApiEndPoints {
  static String get trending => "$kBaseUrl/api/danh-sach/phim-moi-cap-nhat?page=1";
  static String get downloads => "$kBaseUrl/api/danh-sach/phim-moi-cap-nhat?page=1";
  static String get search => '$kBaseUrl/api/tim-kiem';
  static String get hotAndNewMovie => '$kBaseUrl/api/danh-sach/phim-le?page=1&limit=28';
  static String get hotAndNewTv => '$kBaseUrl/api/danh-sach/phim-bo?page=1&limit=28';
  static String get hoatHinh => '$kBaseUrl/api/danh-sach/hoat-hinh?page=1&limit=28';
  static String get tvShows => '$kBaseUrl/api/danh-sach/tv-shows?page=1&limit=28';
  static String get movieDetail => '$kBaseUrl/api/phim/';

  static String theLoai(String slug, [int page = 1]) =>
      '$kBaseUrl/api/the-loai/$slug?page=$page&limit=28';
  static String quocGia(String slug, [int page = 1]) =>
      '$kBaseUrl/api/quoc-gia/$slug?page=$page&limit=28';
  static String phimBoPage([int page = 1]) =>
      '$kBaseUrl/api/danh-sach/phim-bo?page=$page&limit=28';
  static String phimLePage([int page = 1]) =>
      '$kBaseUrl/api/danh-sach/phim-le?page=$page&limit=28';
}
