import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:netflix_clone/application/home/home_bloc.dart';
import 'package:netflix_clone/application/hot_and_new/hot_and_new_bloc.dart';
import 'package:netflix_clone/core/colors/colors.dart';
import 'package:netflix_clone/core/constants.dart';
import 'package:netflix_clone/presentation/main_page/widgets/screen_main_page.dart';

class ScreenSplash extends StatefulWidget {
  const ScreenSplash({Key? key}) : super(key: key);

  @override
  State<ScreenSplash> createState() => _ScreenSplashState();
}

class _ScreenSplashState extends State<ScreenSplash>
    with SingleTickerProviderStateMixin {
  static const _platformChannel = MethodChannel('com.example.netflix_clone/cast');
  String _appVersion = '1.1.7';
  late final AnimationController _controller;
  late final Animation<double> _glowOpacity;
  late final Animation<double> _titleOpacity;
  late final Animation<double> _titleScale;
  late final Animation<double> _titleSpacing;
  late final Animation<double> _shimmerProgress;
  late final Animation<double> _dividerWidth;
  late final Animation<double> _subtitleOpacity;
  late final Animation<double> _subtitleOffset;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2100),
    );

    _glowOpacity = TweenSequence<double>([
      TweenSequenceItem(
        tween: Tween(begin: 0.0, end: 1.0)
            .chain(CurveTween(curve: Curves.easeOut)),
        weight: 45,
      ),
      TweenSequenceItem(
        tween: Tween(begin: 1.0, end: 0.65)
            .chain(CurveTween(curve: Curves.easeInOut)),
        weight: 55,
      ),
    ]).animate(_controller);

    _titleOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.05, 0.45, curve: Curves.easeOut),
    );
    _titleScale = Tween<double>(begin: 0.78, end: 1.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.05, 0.65, curve: Curves.easeOutExpo),
      ),
    );
    _titleSpacing = Tween<double>(begin: 7.0, end: 1.2).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.05, 0.65, curve: Curves.easeOutCubic),
      ),
    );
    _shimmerProgress = Tween<double>(begin: -0.6, end: 1.6).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.32, 0.78, curve: Curves.easeInOut),
      ),
    );
    _dividerWidth = Tween<double>(begin: 0.0, end: 48.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.45, 0.78, curve: Curves.easeOutCubic),
      ),
    );
    _subtitleOpacity = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.52, 0.88, curve: Curves.easeOut),
    );
    _subtitleOffset = Tween<double>(begin: 12.0, end: 0.0).animate(
      CurvedAnimation(
        parent: _controller,
        curve: const Interval(0.52, 0.88, curve: Curves.easeOutCubic),
      ),
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _loadBuildVersion();
      _runIntroAndNavigate();
    });
  }

  Future<void> _loadBuildVersion() async {
    try {
      final v = await _platformChannel.invokeMethod<String>('getAppVersion');
      if (mounted && v != null && v.trim().isNotEmpty) {
        setState(() => _appVersion = v.trim());
      }
    } catch (_) {
      // Giữ fallback từ pubspec version
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _runIntroAndNavigate() async {
    // Tải trước dữ liệu Home + Mới & Hot ngay trong lúc chạy intro splash (2.6s)
    // để vào trang chính là hiện phim tức thì, không khựng chờ mạng.
    try {
      final homeBloc = context.read<HomeBloc>();
      if (homeBloc.state.trendingMovieList.isEmpty) {
        homeBloc.add(const GetHomeScreenData());
      }
      final hotBloc = context.read<HotAndNewBloc>();
      if (hotBloc.state.comingSoonList.isEmpty) {
        hotBloc.add(const LoadDataInComingSoon());
      }
    } catch (_) {}

    await _controller.forward();
    await Future.delayed(const Duration(milliseconds: 550));
    if (!mounted) return;

    // Precache sẵn 8 poster đầu vào RAM imageCache trước khi chuyển trang
    try {
      final movies = context.read<HomeBloc>().state.trendingMovieList;
      for (final m in movies.take(8)) {
        final raw = m.posterPath ?? m.backdropPath ?? '';
        if (raw.isEmpty) continue;
        final url = resolveImageUrl(raw, null);
        if (url.isNotEmpty) {
          precacheImage(
            ResizeImage(NetworkImage(url), width: 320),
            context,
          ).catchError((_) {});
        }
      }
    } catch (_) {}

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 520),
        pageBuilder: (_, __, ___) => const ScreenMainPage(),
        transitionsBuilder: (_, animation, __, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(opacity: curved, child: child);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: backgrounndColor,
      body: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) {
          final shimmer = _shimmerProgress.value;
          return SizedBox.expand(
            child: Stack(
              alignment: Alignment.center,
              children: [
              // Ambient crimson radial glow (no BoxShadow -> Impeller-friendly)
              Container(
                width: 340,
                height: 220,
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    colors: [
                      kNetflixRed.withValues(alpha: 0.24 * _glowOpacity.value),
                      kNetflixRed.withValues(alpha: 0.07 * _glowOpacity.value),
                      Colors.transparent,
                    ],
                    stops: const [0.0, 0.48, 1.0],
                  ),
                ),
              ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Opacity(
                    opacity: _titleOpacity.value,
                    child: Transform.scale(
                      scale: _titleScale.value,
                      child: ShaderMask(
                        blendMode: BlendMode.srcIn,
                        shaderCallback: (bounds) {
                          return LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: const [
                              Color(0xFFFF2A33),
                              kNetflixRed,
                              Color(0xFFFF7A80),
                              kNetflixRed,
                              Color(0xFF9E0008),
                            ],
                            stops: [
                              0.0,
                              (shimmer - 0.18).clamp(0.0, 1.0),
                              shimmer.clamp(0.0, 1.0),
                              (shimmer + 0.18).clamp(0.0, 1.0),
                              1.0,
                            ],
                          ).createShader(bounds);
                        },
                        child: Text(
                          'Nét Lích',
                          style: GoogleFonts.montserrat(
                            color: Colors.white,
                            fontSize: 54,
                            fontWeight: FontWeight.w900,
                            letterSpacing: _titleSpacing.value,
                            height: 1.05,
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Container(
                    width: _dividerWidth.value,
                    height: 2,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(2),
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          kNetflixRed.withValues(alpha: 0.9),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Opacity(
                    opacity: _subtitleOpacity.value,
                    child: Transform.translate(
                      offset: Offset(0, _subtitleOffset.value),
                      child: Text(
                        'by Minh Quan',
                        style: GoogleFonts.montserrat(
                          color: const Color(0xFFD2D2DE),
                          fontSize: 13,
                          fontWeight: FontWeight.w500,
                          letterSpacing: 3.4,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              Positioned(
                right: 18,
                bottom: 14,
                child: SafeArea(
                  top: false,
                  child: Text(
                    'v$_appVersion',
                    style: GoogleFonts.montserrat(
                      color: const Color(0x66FFFFFF),
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      letterSpacing: 1.2,
                    ),
                  ),
                ),
              ),
            ],
            ),
          );
        },
      ),
    );
  }
}
