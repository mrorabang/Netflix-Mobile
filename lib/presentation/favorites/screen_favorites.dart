import 'package:flutter/material.dart';
import 'package:netflix_clone/core/colors/colors.dart';
import 'package:netflix_clone/infrastructure/local_storage/local_user_store.dart';
import 'package:netflix_clone/presentation/decriptions/Screen_decription.dart';
import 'package:netflix_clone/presentation/watch/screen_watch.dart';
import 'package:netflix_clone/presentation/widgets/display_name_dialog.dart';
import 'package:netflix_clone/presentation/widgets/smooth_ui.dart';

class ScreenFavorites extends StatelessWidget {
  const ScreenFavorites({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final isTv = TvMode.isTv(context);
    final bottomPad = isTv ? 28.0 : 96.0;

    return Scaffold(
      backgroundColor: backgrounndColor,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            // Header: Yêu thích + tên hiển thị của thiết bị
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  isTv ? 28 : 16,
                  isTv ? 20 : 14,
                  isTv ? 28 : 16,
                  12,
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.favorite_rounded,
                      color: kNetflixRed,
                      size: 26,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Yêu thích',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.w900,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    ValueListenableBuilder<String?>(
                      valueListenable:
                          LocalUserStore.instance.displayNameNotifier,
                      builder: (context, displayName, _) {
                        final label = (displayName != null &&
                                displayName.trim().isNotEmpty)
                            ? displayName.trim()
                            : 'Đặt tên';
                        return ScaleTap(
                          showFocusRing: true,
                          focusBorderRadius: 20,
                          onTap: () => showDisplayNamePromptDialog(
                            context,
                            barrierDismissible: true,
                            initialName: displayName,
                          ),
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              color: kSurfaceColor,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(
                                color: const Color(0x26FFFFFF),
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(
                                  Icons.person_outline_rounded,
                                  color: Colors.white70,
                                  size: 15,
                                ),
                                const SizedBox(width: 5),
                                ConstrainedBox(
                                  constraints:
                                      const BoxConstraints(maxWidth: 120),
                                  child: Text(
                                    label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 4),
                                const Icon(
                                  Icons.edit_rounded,
                                  color: kGray,
                                  size: 13,
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),

            // ─── Section 1: XEM TIẾP (Continue Watching) ─────────────────────
            SliverToBoxAdapter(
              child: ValueListenableBuilder<List<WatchProgressItem>>(
                valueListenable: LocalUserStore.instance.watchProgressNotifier,
                builder: (context, items, _) {
                  return Padding(
                    padding: EdgeInsets.fromLTRB(
                      isTv ? 28 : 16,
                      6,
                      isTv ? 28 : 16,
                      18,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 4,
                              height: 18,
                              decoration: BoxDecoration(
                                color: kNetflixRed,
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                'XEM TIẾP',
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: 0.6,
                                ),
                              ),
                            ),
                            if (items.isNotEmpty)
                              ScaleTap(
                                showFocusRing: true,
                                focusBorderRadius: 10,
                                onTap: () => LocalUserStore.instance
                                    .clearWatchProgress(),
                                child: const Padding(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 3,
                                  ),
                                  child: Text(
                                    'Xóa tất cả',
                                    style: TextStyle(
                                      color: kGray,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        if (items.isEmpty)
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 20,
                            ),
                            decoration: BoxDecoration(
                              color: kSurfaceColor,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(
                                color: const Color(0x18FFFFFF),
                              ),
                            ),
                            child: const Row(
                              children: [
                                Icon(
                                  Icons.play_circle_outline_rounded,
                                  color: kGray,
                                  size: 28,
                                ),
                                SizedBox(width: 12),
                                Expanded(
                                  child: Text(
                                    'Các phim bạn đang xem dở sẽ tự động lưu tại đây để tiếp tục xem đúng đoạn.',
                                    style: TextStyle(
                                      color: kGray,
                                      fontSize: 12.5,
                                      height: 1.4,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          SizedBox(
                            height: isTv ? 220 : 196,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: items.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (ctx, index) {
                                final item = items[index];
                                return _ContinueWatchingCard(
                                  item: item,
                                  width: isTv ? 236 : 196,
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),

            // ─── Section 2: Danh sách yêu thích (Favorites) ──────────────────
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  isTv ? 28 : 16,
                  4,
                  isTv ? 28 : 16,
                  12,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 4,
                      height: 18,
                      decoration: BoxDecoration(
                        color: kNetflixRed,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 8),
                    const Text(
                      'Danh sách yêu thích',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),

            ValueListenableBuilder<List<FavoriteMovieItem>>(
              valueListenable: LocalUserStore.instance.favoritesNotifier,
              builder: (context, favorites, _) {
                if (favorites.isEmpty) {
                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(
                        isTv ? 28 : 16,
                        0,
                        isTv ? 28 : 16,
                        bottomPad,
                      ),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 28,
                        ),
                        decoration: BoxDecoration(
                          color: kSurfaceColor,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: const Color(0x18FFFFFF)),
                        ),
                        child: const Column(
                          children: [
                            Icon(
                              Icons.favorite_border_rounded,
                              color: kGray,
                              size: 38,
                            ),
                            SizedBox(height: 10),
                            Text(
                              'Chưa có phim yêu thích nào',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            SizedBox(height: 6),
                            Text(
                              'Nhấn biểu tượng Yêu thích hoặc + Danh sách ở trang chi tiết phim để lưu lại trên thiết bị.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: kGray,
                                fontSize: 12.5,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                }

                final width = MediaQuery.of(context).size.width;
                final crossAxisCount = width >= 900
                    ? 5
                    : (width >= 600 ? 4 : 3);

                return SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    isTv ? 28 : 16,
                    0,
                    isTv ? 28 : 16,
                    bottomPad,
                  ),
                  sliver: SliverGrid(
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: crossAxisCount,
                      crossAxisSpacing: 10,
                      mainAxisSpacing: 12,
                      childAspectRatio: 0.60,
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (ctx, index) {
                        final fav = favorites[index];
                        return _FavoriteMovieCard(item: fav);
                      },
                      childCount: favorites.length,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ContinueWatchingCard extends StatelessWidget {
  final WatchProgressItem item;
  final double width;

  const _ContinueWatchingCard({
    required this.item,
    required this.width,
  });

  void _openResume(BuildContext context) {
    if (item.streamUrl.trim().isNotEmpty) {
      final displayTitle = item.episodeName.isNotEmpty
          ? '${item.title} - ${item.episodeName}'
          : item.title;
      Navigator.push(
        context,
        netflixRoute(
          ScreenWatch(
            url: item.streamUrl,
            title: displayTitle,
            movieId: item.movieId,
            movieTitle: item.title,
            posterUrl: item.posterUrl,
            episodeSlug: item.episodeSlug,
            episodeName: item.episodeName,
            initialPositionSec: item.currentSec,
          ),
        ),
      );
    } else if (item.movieId.isNotEmpty) {
      Navigator.push(
        context,
        netflixRoute(ScreenDescription(id: item.movieId)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final timeLabel = item.formattedDuration.isNotEmpty
        ? '${item.formattedPosition} / ${item.formattedDuration}'
        : 'Đã xem ${item.formattedPosition}';

    return SizedBox(
      width: width,
      child: ScaleTap(
        pressedScale: 0.96,
        showFocusRing: true,
        focusBorderRadius: 12,
        onTap: () => _openResume(context),
        child: Container(
          decoration: BoxDecoration(
            color: kCardColor,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0x1FFFFFFF)),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    if (item.posterUrl.isNotEmpty)
                      SmoothNetworkImage(
                        imageUrl: item.posterUrl,
                        cacheWidth: 480,
                        borderRadius: 0,
                      )
                    else
                      Container(
                        color: const Color(0xFF1A1A24),
                        alignment: Alignment.center,
                        child: const Icon(
                          Icons.movie_rounded,
                          color: kGray,
                          size: 32,
                        ),
                      ),
                    const DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [
                            Color(0x33000000),
                            Colors.transparent,
                            Color(0xCC000000),
                          ],
                          stops: [0.0, 0.45, 1.0],
                        ),
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 40,
                        height: 40,
                        decoration: BoxDecoration(
                          color: Colors.black54,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white60, width: 1.4),
                        ),
                        child: const Icon(
                          Icons.play_arrow_rounded,
                          color: Colors.white,
                          size: 24,
                        ),
                      ),
                    ),
                    if (item.episodeName.isNotEmpty)
                      Positioned(
                        top: 7,
                        left: 7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2.5,
                          ),
                          decoration: BoxDecoration(
                            color: const Color(0xD9E50914),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.episodeName,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                      ),
                    Positioned(
                      top: 5,
                      right: 5,
                      child: GestureDetector(
                        onTap: () => LocalUserStore.instance
                            .removeWatchProgress(item.movieId),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: const BoxDecoration(
                            color: Color(0xB3000000),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.close_rounded,
                            color: Colors.white70,
                            size: 14,
                          ),
                        ),
                      ),
                    ),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: LinearProgressIndicator(
                        value: item.progressRatio > 0 ? item.progressRatio : 0.15,
                        minHeight: 3.5,
                        backgroundColor: Colors.white24,
                        valueColor:
                            const AlwaysStoppedAnimation<Color>(kNetflixRed),
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(9, 7, 9, 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      item.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      timeLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: kGray,
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FavoriteMovieCard extends StatelessWidget {
  final FavoriteMovieItem item;

  const _FavoriteMovieCard({required this.item});

  @override
  Widget build(BuildContext context) {
    return ScaleTap(
      pressedScale: 0.95,
      showFocusRing: true,
      focusBorderRadius: 10,
      onTap: () {
        if (item.movieId.isNotEmpty) {
          Navigator.push(
            context,
            netflixRoute(ScreenDescription(id: item.movieId)),
          );
        }
      },
      child: Container(
        decoration: BoxDecoration(
          color: kCardColor,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: const Color(0x18FFFFFF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  if (item.posterUrl.isNotEmpty)
                    SmoothNetworkImage(
                      imageUrl: item.posterUrl,
                      cacheWidth: 360,
                      borderRadius: 0,
                    )
                  else
                    Container(
                      color: const Color(0xFF1A1A24),
                      alignment: Alignment.center,
                      child: const Icon(
                        Icons.movie_rounded,
                        color: kGray,
                        size: 28,
                      ),
                    ),
                  Positioned(
                    top: 5,
                    right: 5,
                    child: GestureDetector(
                      onTap: () =>
                          LocalUserStore.instance.removeFavorite(item.movieId),
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: const BoxDecoration(
                          color: Color(0xB3000000),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.close_rounded,
                          color: Colors.white70,
                          size: 14,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(7, 6, 7, 7),
              child: Text(
                item.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
