import 'package:flutter_test/flutter_test.dart';
import 'package:netflix_clone/infrastructure/local_storage/local_user_store.dart';
import 'package:netflix_clone/infrastructure/watch_party/watch_party_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    await LocalUserStore.instance.resetForTest(prefs: prefs);
  });

  group('LocalUserStore', () {
    test('persists display name once and syncs with WatchPartyService',
        () async {
      final store = LocalUserStore.instance;
      expect(store.hasDisplayName, isFalse);

      await store.setDisplayName('  Anh Khoa  ');
      expect(store.hasDisplayName, isTrue);
      expect(store.displayName, 'Anh Khoa');
      expect(WatchPartyService.instance.username, 'Anh Khoa');

      // Simulate fresh app restart reading from the same SharedPreferences
      final prefs = await SharedPreferences.getInstance();
      await store.resetForTest(prefs: prefs);
      expect(store.hasDisplayName, isTrue);
      expect(store.displayName, 'Anh Khoa');
    });

    test('manages local search history with dedupe, cap, remove, and clear',
        () async {
      final store = LocalUserStore.instance;
      await store.addSearchQuery('Conan');
      await store.addSearchQuery('Slime');
      await store.addSearchQuery('conan'); // case-insensitive dedupe

      expect(store.searchHistoryNotifier.value, ['conan', 'Slime']);

      for (int i = 0; i < 20; i++) {
        await store.addSearchQuery('Keyword $i');
      }
      expect(
        store.searchHistoryNotifier.value.length,
        LocalUserStore.maxSearchHistory,
      );
      expect(store.searchHistoryNotifier.value.first, 'Keyword 19');

      await store.removeSearchQuery('Keyword 19');
      expect(store.searchHistoryNotifier.value.first, 'Keyword 18');

      await store.clearSearchHistory();
      expect(store.searchHistoryNotifier.value, isEmpty);
    });

    test('saves, resumes, updates, and removes watch progress', () async {
      final store = LocalUserStore.instance;
      await store.saveWatchProgress(
        const WatchProgressItem(
          movieId: 'dao-hai-tac',
          title: 'Đảo Hải Tặc',
          posterUrl: 'https://example.com/poster.jpg',
          episodeSlug: 'Tập 10',
          episodeName: 'Tập 10',
          streamUrl: 'https://player.phimapi.com/player/?url=abc',
          currentSec: 325.0,
          durationSec: 1440.0,
          updatedAt: 1000,
        ),
      );

      final found = store.getProgressForMovie(
        'dao-hai-tac',
        episodeSlug: 'Tập 10',
      );
      expect(found, isNotNull);
      expect(found!.currentSec, 325.0);
      expect(found.formattedPosition, '05:25');
      expect(
        store.getProgressForMovie('dao-hai-tac', episodeSlug: 'Tập 11'),
        isNull,
      );

      // Re-init simulates restart
      final prefs = await SharedPreferences.getInstance();
      await store.resetForTest(prefs: prefs);
      expect(store.watchProgressNotifier.value.length, 1);
      expect(store.watchProgressNotifier.value.first.movieId, 'dao-hai-tac');

      // Completing >= 97% removes from Continue Watching
      await store.saveWatchProgress(
        const WatchProgressItem(
          movieId: 'dao-hai-tac',
          title: 'Đảo Hải Tặc',
          posterUrl: 'https://example.com/poster.jpg',
          episodeSlug: 'Tập 10',
          episodeName: 'Tập 10',
          streamUrl: 'https://player.phimapi.com/player/?url=abc',
          currentSec: 1432.0,
          durationSec: 1440.0,
          updatedAt: 2000,
        ),
      );
      expect(store.watchProgressNotifier.value, isEmpty);
    });

    test('toggles and persists favorites', () async {
      final store = LocalUserStore.instance;
      final added = await store.toggleFavorite(
        movieId: 'mai-2024',
        title: 'Mai',
        posterUrl: 'https://example.com/mai.jpg',
      );
      expect(added, isTrue);
      expect(store.isFavorite('mai-2024'), isTrue);

      final prefs = await SharedPreferences.getInstance();
      await store.resetForTest(prefs: prefs);
      expect(store.isFavorite('mai-2024'), isTrue);
      expect(store.favoritesNotifier.value.first.title, 'Mai');

      final removed = await store.toggleFavorite(
        movieId: 'mai-2024',
        title: 'Mai',
      );
      expect(removed, isFalse);
      expect(store.isFavorite('mai-2024'), isFalse);
    });
  });
}
