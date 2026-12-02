import 'dart:async';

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
  StreamSubscription<DeviceBanInfo?>? _banSub;
  DeviceBanInfo? _banInfo;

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
    _banSub?.cancel();
    LocalUserStore.instance.displayNameNotifier.removeListener(_onLocalUserChanged);
    for (final node in _pageFocusNodes) {
      node.dispose();
    }
    super.dispose();
  }

  void _onLocalUserChanged() {
    WatchPartyService.instance.sendDeviceHello(isTv: TvMode.isNativeAndroidTv);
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
    _banInfo = WatchPartyService.instance.currentBan;
    _banSub = WatchPartyService.instance.banStream.listen((ban) {
      if (mounted) {
        setState(() => _banInfo = ban);
      }
    });
    LocalUserStore.instance.displayNameNotifier.addListener(_onLocalUserChanged);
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
      WatchPartyService.instance.connect();
      WatchPartyService.instance.sendDeviceHello(isTv: TvMode.isNativeAndroidTv);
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

    if (_banInfo != null) {
      return PopScope(
        canPop: false,
        child: Scaffold(
          backgroundColor: const Color(0xFF0A0A12),
          body: Center(
            child: Container(
              constraints: const BoxConstraints(maxWidth: 420),
              margin: const EdgeInsets.all(24),
              padding: const EdgeInsets.all(24),
              decoration: BoxDecoration(
                color: const Color(0xFF161622),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.block_rounded, color: Colors.redAccent, size: 52),
                  const SizedBox(height: 12),
                  const Text(
                    'Thiết bị đã bị tạm chặn',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 19,
                      fontWeight: FontWeight.bold,
                    ),
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _banInfo!.reason,
                    style: const TextStyle(color: Colors.white70, fontSize: 14),
                    textAlign: TextAlign.center,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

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
