import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:netflix_clone/application/home/home_bloc.dart';
import 'package:netflix_clone/core/colors/colors.dart';
import 'package:netflix_clone/infrastructure/local_storage/local_user_store.dart';
import 'package:netflix_clone/infrastructure/watch_party/watch_party_service.dart';
import 'package:netflix_clone/presentation/favorites/screen_favorites.dart';
import 'package:netflix_clone/presentation/home/Screen_home.dart';
import 'package:netflix_clone/presentation/main_page/widgets/bottom_nav.dart';
import 'package:netflix_clone/presentation/main_page/widgets/tv_side_nav.dart';
import 'package:netflix_clone/presentation/new_and_hot/screen_new_and_hot.dart';
import 'package:netflix_clone/presentation/search/screen_search.dart';
import 'package:netflix_clone/presentation/watch_party/screen_watch_party_lobby.dart';
import 'package:netflix_clone/presentation/widgets/display_name_dialog.dart';
import 'package:netflix_clone/presentation/widgets/smooth_ui.dart';

class ScreenMainPage extends StatefulWidget {
  const ScreenMainPage({Key? key}) : super(key: key);

  @override
  State<ScreenMainPage> createState() => _ScreenMainPageState();
}

class _ScreenMainPageState extends State<ScreenMainPage> {
  static const _deepLinkChannel = MethodChannel('com.example.netflix_clone/cast');

  late final List<FocusNode> _pageFocusNodes = List.generate(
    5,
    (i) => FocusNode(debugLabel: 'tv_tab_page_$i', skipTraversal: true, canRequestFocus: false),
  );

  late final List<Widget> _pages = const [
    ScreenHome(key: PageStorageKey('home_screen')),
    ScreenNewAndHot(key: PageStorageKey('new_and_hot_screen')),
    ScreenSearch(
      key: PageStorageKey('search_tab_screen'),
      isEmbeddedTab: true,
    ),
    ScreenWatchPartyLobby(
      key: PageStorageKey('party_tab_screen'),
      isEmbeddedTab: true,
    ),
    ScreenFavorites(
      key: PageStorageKey('favorites_tab_screen'),
    ),
  ];

  @override
  void dispose() {
    for (final node in _pageFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _moveFocusToActiveTabContent() {
    final safeIndex = indexChangeNotifier.value.clamp(0, _pages.length - 1);
    final node = _pageFocusNodes[safeIndex];
    if (!node.nextFocus()) {
      final ctx = node.context;
      if (ctx != null) {
        FocusScope.of(ctx).nextFocus();
      }
    }
  }

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final homeBloc = context.read<HomeBloc>();
      if (homeBloc.state.trendingMovieList.isEmpty) {
        homeBloc.add(const GetHomeScreenData());
      }
      if (!LocalUserStore.instance.isInitialized) {
        await LocalUserStore.instance.init();
      }
      if (!mounted) return;
      if (!LocalUserStore.instance.hasDisplayName) {
        await showDisplayNamePromptDialog(
          context,
          barrierDismissible: false,
        );
      }
    });
  }

  Future<void> _initDeepLinks() async {
    _deepLinkChannel.setMethodCallHandler((call) async {
      if (call.method == 'onDeepLink') {
        _handleDeepLinkUrl(call.arguments?.toString());
      }
    });
    try {
      final initialLink =
          await _deepLinkChannel.invokeMethod<String>('getInitialDeepLink');
      _handleDeepLinkUrl(initialLink);
    } catch (_) {
      // Bỏ qua trên nền tảng không hỗ trợ
    }
  }

  void _handleDeepLinkUrl(String? rawUrl) {
    final roomId = WatchPartyService.extractRoomIdFromLink(rawUrl);
    if (roomId == null || roomId.isEmpty) return;
    indexChangeNotifier.value = 3; // Chuyển sang tab Watch Party
    WatchPartyService.instance.handleIncomingDeepLink(rawUrl);
  }

  @override
  Widget build(BuildContext context) {
    final isTv = TvMode.isTv(context);

    final pageBody = ValueListenableBuilder<int>(
      valueListenable: indexChangeNotifier,
      builder: (context, index, _) {
        final safeIndex = index.clamp(0, _pages.length - 1);
        return IndexedStack(
          index: safeIndex,
          children: [
            for (int i = 0; i < _pages.length; i++)
              ExcludeFocus(
                excluding: i != safeIndex,
                child: TickerMode(
                  enabled: i == safeIndex,
                  child: FocusTraversalGroup(
                    child: Focus(
                      focusNode: _pageFocusNodes[i],
                      skipTraversal: true,
                      canRequestFocus: false,
                      child: _pages[i],
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );

    if (isTv) {
      return Scaffold(
        backgroundColor: backgrounndColor,
        body: Row(
          children: [
            TvSideNavigationRail(
              onMoveRight: _moveFocusToActiveTabContent,
            ),
            Expanded(child: pageBody),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: backgrounndColor,
      extendBody: true,
      body: pageBody,
      bottomNavigationBar: const BottomNaviagtionWidget(),
    );
  }
}
