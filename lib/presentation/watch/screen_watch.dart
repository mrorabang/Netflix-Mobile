import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:netflix_clone/core/colors/colors.dart';
import 'package:netflix_clone/infrastructure/local_storage/local_user_store.dart';
import 'package:netflix_clone/infrastructure/watch_party/watch_party_service.dart';
import 'package:netflix_clone/presentation/widgets/smooth_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

class ScreenWatch extends StatefulWidget {
  final String url;
  final String title;
  final String? movieId;
  final String? movieTitle;
  final String? posterUrl;
  final String? episodeSlug;
  final String? episodeName;
  final double? initialPositionSec;

  const ScreenWatch({
    Key? key,
    required this.url,
    required this.title,
    this.movieId,
    this.movieTitle,
    this.posterUrl,
    this.episodeSlug,
    this.episodeName,
    this.initialPositionSec,
  }) : super(key: key);

  @override
  State<ScreenWatch> createState() => _ScreenWatchState();
}

class _ScreenWatchState extends State<ScreenWatch> with WidgetsBindingObserver {
  late final WebViewController _controller;
  bool _isLoading = true;
  bool _showControls = true;
  String? _osdActionLabel;
  IconData? _osdActionIcon;
  Timer? _hideTimer;
  Timer? _osdTimer;
  Timer? _progressTimer;
  double _lastCurrentSec = 0.0;
  double _lastDurationSec = 0.0;
  double _resumeTargetSec = 0.0;
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _resolveInitialResumePosition();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    if (TvMode.isNativeAndroidTv) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeRight,
        DeviceOrientation.landscapeLeft,
      ]);
    } else {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeRight,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.portraitUp,
      ]);
    }

    _scheduleHideControls();

    String playUrl = widget.url.trim();
    if (playUrl.contains('.m3u8') && !playUrl.contains('player')) {
      playUrl =
          'https://player.phimapi.com/player/?url=${Uri.encodeComponent(playUrl)}';
    }

    late final PlatformWebViewControllerCreationParams params;
    if (WebViewPlatform.instance is WebKitWebViewPlatform) {
      params = WebKitWebViewControllerCreationParams(
        allowsInlineMediaPlayback: true,
        mediaTypesRequiringUserAction: const <PlaybackMediaTypes>{},
      );
    } else {
      params = const PlatformWebViewControllerCreationParams();
    }

    final WebViewController controller =
        WebViewController.fromPlatformCreationParams(params);

    if (controller.platform is AndroidWebViewController) {
      AndroidWebViewController.enableDebugging(false);
      (controller.platform as AndroidWebViewController)
          .setMediaPlaybackRequiresUserGesture(false);
    }

    controller
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(Colors.black)
      ..addJavaScriptChannel(
        'WatchProgressBridge',
        onMessageReceived: _handleProgressMessage,
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (String url) {
            if (mounted) {
              setState(() {
                _isLoading = false;
              });
              _injectAutoPlay();
            }
          },
          onWebResourceError: (WebResourceError error) {
            debugPrint('WebResourceError: ${error.description}');
          },
        ),
      )
      ..loadRequest(Uri.parse(playUrl));

    _controller = controller;
    _sendWatchingTelemetry();
    int tickCount = 0;
    _progressTimer = Timer.periodic(
      const Duration(seconds: 5),
      (_) {
        _persistProgress();
        tickCount += 1;
        if (tickCount % 3 == 0) {
          _sendWatchingTelemetry();
        }
      },
    );

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _focusNode.requestFocus();
    });
  }

  void _resolveInitialResumePosition() {
    final explicit = widget.initialPositionSec;
    if (explicit != null && explicit.isFinite && explicit > 2.0) {
      _resumeTargetSec = explicit;
      _lastCurrentSec = explicit;
      return;
    }
    final movieId = widget.movieId?.trim() ?? '';
    if (movieId.isNotEmpty) {
      final saved = LocalUserStore.instance.getProgressForMovie(
        movieId,
        episodeSlug: widget.episodeSlug,
      );
      if (saved != null && saved.currentSec > 2.0) {
        _resumeTargetSec = saved.currentSec;
        _lastCurrentSec = saved.currentSec;
        _lastDurationSec = saved.durationSec;
      }
    }
  }

  void _handleProgressMessage(JavaScriptMessage msg) {
    try {
      final decoded = jsonDecode(msg.message);
      if (decoded is! Map) return;
      final type = (decoded['type'] ?? '').toString();
      final ct = (decoded['currentTime'] as num?)?.toDouble();
      final dur = (decoded['duration'] as num?)?.toDouble();
      if (ct != null && ct.isFinite && ct >= 0) {
        _lastCurrentSec = ct;
      }
      if (dur != null && dur.isFinite && dur > 0) {
        _lastDurationSec = dur;
      }
      if (type == 'resumed' && mounted && ct != null && ct > 2.0) {
        _showOsdFeedback(
          Icons.history_rounded,
          'Tiếp tục từ ${WatchProgressItem.formatDurationSec(ct)}',
        );
      } else if (type == 'pause' || type == 'unload') {
        _persistProgress();
      }
    } catch (_) {}
  }

  void _sendWatchingTelemetry() {
    final title = (widget.movieTitle != null && widget.movieTitle!.trim().isNotEmpty)
        ? widget.movieTitle!.trim()
        : widget.title;
    WatchPartyService.instance.sendDeviceActivity(
      status: 'watching',
      movieSlug: widget.movieId?.trim(),
      movieTitle: title,
      episodeName: widget.episodeName,
      posterUrl: widget.posterUrl,
      currentTimeSec: _lastCurrentSec.isFinite ? _lastCurrentSec.floor() : 0,
      durationSec: _lastDurationSec.isFinite ? _lastDurationSec.floor() : 0,
    );
  }

  void _persistProgress() {
    final movieId = widget.movieId?.trim() ?? '';
    if (movieId.isEmpty || !_lastCurrentSec.isFinite || _lastCurrentSec < 1.0) {
      return;
    }
    LocalUserStore.instance.saveWatchProgress(
      WatchProgressItem(
        movieId: movieId,
        title: (widget.movieTitle != null && widget.movieTitle!.trim().isNotEmpty)
            ? widget.movieTitle!.trim()
            : widget.title,
        posterUrl: widget.posterUrl ?? '',
        episodeSlug: widget.episodeSlug ?? '',
        episodeName: widget.episodeName ?? '',
        streamUrl: widget.url,
        currentSec: _lastCurrentSec,
        durationSec: _lastDurationSec,
        updatedAt: DateTime.now().millisecondsSinceEpoch,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached) {
      _persistProgress();
    }
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 5), () {
      if (mounted && !_isLoading) {
        setState(() => _showControls = false);
      }
    });
  }

  void _revealControlsTemporarily() {
    if (!_showControls) {
      setState(() => _showControls = true);
    }
    _scheduleHideControls();
  }

  void _showOsdFeedback(IconData icon, String label) {
    _osdTimer?.cancel();
    setState(() {
      _osdActionIcon = icon;
      _osdActionLabel = label;
    });
    _osdTimer = Timer(const Duration(milliseconds: 1100), () {
      if (mounted) {
        setState(() {
          _osdActionLabel = null;
          _osdActionIcon = null;
        });
      }
    });
  }

  void _injectAutoPlay() {
    final resumeSec = _resumeTargetSec > 2.0 ? _resumeTargetSec : 0.0;
    final js = '''
      (function() {
        var resumeTarget = $resumeSec;
        var hasResumed = resumeTarget <= 2;

        function postProgress(type) {
          try {
            if (!window.WatchProgressBridge || !window.WatchProgressBridge.postMessage) return;
            var ct = 0;
            var dur = 0;
            var paused = true;
            if (window.jwplayer && typeof window.jwplayer === 'function') {
              var p = window.jwplayer();
              if (p && typeof p.getPosition === 'function') {
                ct = Number(p.getPosition()) || 0;
                dur = Number(p.getDuration()) || 0;
                paused = p.getState && p.getState() !== 'playing';
              }
            }
            if (ct <= 0) {
              var v = document.querySelector('video');
              if (v) {
                ct = Number(v.currentTime) || 0;
                dur = Number(v.duration) || 0;
                paused = !!v.paused;
              }
            }
            if (Number.isFinite(ct) && ct >= 0) {
              window.WatchProgressBridge.postMessage(JSON.stringify({
                type: type,
                currentTime: ct,
                duration: Number.isFinite(dur) ? dur : 0,
                paused: paused
              }));
            }
          } catch(e) {}
        }

        function tryResume() {
          if (hasResumed) return;
          try {
            if (window.jwplayer && typeof window.jwplayer === 'function') {
              var p = window.jwplayer();
              if (p && typeof p.seek === 'function') {
                var dur = Number(p.getDuration && p.getDuration()) || 0;
                var state = p.getState ? p.getState() : '';
                if (dur > 0 || state === 'playing' || state === 'buffering') {
                  var safeT = (dur > 10 && resumeTarget >= dur - 5) ? Math.max(0, dur - 10) : resumeTarget;
                  p.seek(safeT);
                  hasResumed = true;
                  if (window.WatchProgressBridge && window.WatchProgressBridge.postMessage) {
                    window.WatchProgressBridge.postMessage(JSON.stringify({ type: 'resumed', currentTime: safeT, duration: dur }));
                  }
                  return;
                }
              }
            }
          } catch(e) {}

          var v = document.querySelector('video');
          if (v && v.readyState >= 1) {
            var dur = Number(v.duration) || 0;
            var safeT = (dur > 10 && resumeTarget >= dur - 5) ? Math.max(0, dur - 10) : resumeTarget;
            try {
              v.currentTime = safeT;
              hasResumed = true;
              if (window.WatchProgressBridge && window.WatchProgressBridge.postMessage) {
                window.WatchProgressBridge.postMessage(JSON.stringify({ type: 'resumed', currentTime: safeT, duration: dur }));
              }
            } catch(e) {}
          }
        }

        function bindVideoListeners() {
          var v = document.querySelector('video');
          if (v && !v.__wpProgressBound) {
            v.__wpProgressBound = true;
            v.addEventListener('pause', function() { postProgress('pause'); });
            v.addEventListener('seeked', function() { postProgress('progress'); });
            v.addEventListener('loadedmetadata', function() { tryResume(); });
          }
        }

        function tryPlay() {
          try {
            if (window.jwplayer && typeof window.jwplayer === 'function') {
              var p = window.jwplayer();
              if (p && typeof p.play === 'function') {
                p.setMute(false);
                p.play();
              }
            }
          } catch(e) {}

          var v = document.querySelector('video');
          if (v) {
            v.muted = false;
            v.play().catch(function() {
              v.muted = true;
              v.play().then(function() {
                setTimeout(function() { v.muted = false; }, 300);
              }).catch(function() {});
            });
          }

          var buttons = document.querySelectorAll(
            '.jw-display-icon-container, .jw-icon-playback, .art-icon-state, .dplayer-play-icon, button.play, .play-button, .vjs-big-play-button'
          );
          buttons.forEach(function(b) {
            try { b.click(); } catch(e) {}
          });
        }

        tryPlay();
        bindVideoListeners();
        tryResume();
        var count = 0;
        var timer = setInterval(function() {
          count++;
          tryPlay();
          bindVideoListeners();
          tryResume();
          var v = document.querySelector('video');
          if (hasResumed && ((v && !v.paused) || count > 20)) {
            clearInterval(timer);
          } else if (count > 55) {
            clearInterval(timer);
          }
        }, 350);

        if (!window.__wpProgressInterval) {
          window.__wpProgressInterval = setInterval(function() {
            bindVideoListeners();
            postProgress('progress');
          }, 3000);
          window.addEventListener('pagehide', function() { postProgress('unload'); });
          window.addEventListener('beforeunload', function() { postProgress('unload'); });
        }
      })();
    ''';
    _controller.runJavaScript(js);
  }

  void _togglePlayPause() {
    _revealControlsTemporarily();
    _showOsdFeedback(Icons.play_arrow_rounded, 'Phát / Tạm dừng');
    const js = '''
      (function() {
        try {
          if (window.jwplayer && typeof window.jwplayer === 'function') {
            var p = window.jwplayer();
            if (p) {
              p.getState() === 'playing' ? p.pause() : p.play();
              return;
            }
          }
        } catch(e) {}
        var v = document.querySelector('video');
        if (v) {
          v.paused ? v.play() : v.pause();
        }
      })();
    ''';
    _controller.runJavaScript(js);
  }

  void _setPlaying(bool play) {
    _revealControlsTemporarily();
    _showOsdFeedback(
      play ? Icons.play_arrow_rounded : Icons.pause_rounded,
      play ? 'Tiếp tục phát' : 'Tạm dừng',
    );
    final js = '''
      (function() {
        try {
          if (window.jwplayer && typeof window.jwplayer === 'function') {
            var p = window.jwplayer();
            if (p) {
              ${play ? 'p.play();' : 'p.pause();'}
              return;
            }
          }
        } catch(e) {}
        var v = document.querySelector('video');
        if (v) {
          ${play ? 'v.play();' : 'v.pause();'}
        }
      })();
    ''';
    _controller.runJavaScript(js);
  }

  void _seekRelative(int seconds) {
    _revealControlsTemporarily();
    _showOsdFeedback(
      seconds < 0 ? Icons.replay_10_rounded : Icons.forward_10_rounded,
      seconds < 0 ? 'Lùi ${seconds.abs()} giây' : 'Tua +$seconds giây',
    );
    final js = '''
      (function() {
        try {
          if (window.jwplayer && typeof window.jwplayer === 'function') {
            var p = window.jwplayer();
            if (p) {
              p.seek(Math.max(0, p.getPosition() + ($seconds)));
              return;
            }
          }
        } catch(e) {}
        var v = document.querySelector('video');
        if (v) {
          v.currentTime = Math.max(0, v.currentTime + ($seconds));
        }
      })();
    ''';
    _controller.runJavaScript(js);
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.select ||
        key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.gameButtonA ||
        key == LogicalKeyboardKey.space ||
        key == LogicalKeyboardKey.mediaPlayPause) {
      _togglePlayPause();
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.mediaPlay) {
      _setPlaying(true);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.mediaPause) {
      _setPlaying(false);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.mediaRewind) {
      _seekRelative(-10);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.mediaFastForward) {
      _seekRelative(10);
      return KeyEventResult.handled;
    } else if (key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.arrowDown) {
      _revealControlsTemporarily();
      return KeyEventResult.handled;
    }

    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _persistProgress();
    WatchPartyService.instance.sendDeviceActivity(status: 'browsing');
    WidgetsBinding.instance.removeObserver(this);
    _progressTimer?.cancel();
    _hideTimer?.cancel();
    _osdTimer?.cancel();
    _focusNode.dispose();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    if (TvMode.isNativeAndroidTv) {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeRight,
        DeviceOrientation.landscapeLeft,
      ]);
    } else {
      SystemChrome.setPreferredOrientations(const [
        DeviceOrientation.landscapeRight,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.portraitUp,
        DeviceOrientation.portraitDown,
      ]);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isTv = TvMode.isTv(context);
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, result) {
        _persistProgress();
        if (!didPop) {
          Navigator.of(context).pop();
        }
      },
      child: Focus(
        focusNode: _focusNode,
        autofocus: true,
        onKeyEvent: _handleKeyEvent,
        child: Scaffold(
          backgroundColor: Colors.black,
          body: Listener(
            behavior: HitTestBehavior.translucent,
            onPointerDown: (_) => _revealControlsTemporarily(),
            child: Stack(
              children: [
                Positioned.fill(
                  child: WebViewWidget(controller: _controller),
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    ignoring: !_showControls,
                    child: AnimatedOpacity(
                      opacity: _showControls ? 1.0 : 0.0,
                      duration: const Duration(milliseconds: 260),
                      child: Container(
                        decoration: const BoxDecoration(
                          gradient: LinearGradient(
                            colors: [Color(0xE6000000), Colors.transparent],
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                          ),
                        ),
                        padding: EdgeInsets.fromLTRB(
                          isTv ? 28 : 12,
                          MediaQuery.of(context).padding.top + (isTv ? 18 : 6),
                          isTv ? 28 : 16,
                          20,
                        ),
                        child: Row(
                          children: [
                            ScaleTap(
                              onTap: () => Navigator.of(context).pop(),
                              showFocusRing: true,
                              focusBorderRadius: 24,
                              child: Container(
                                width: isTv ? 44 : 38,
                                height: isTv ? 44 : 38,
                                decoration: BoxDecoration(
                                  color: const Color(0x99000000),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Colors.white24,
                                    width: 1,
                                  ),
                                ),
                                child: Icon(
                                  Icons.arrow_back_ios_new_rounded,
                                  color: Colors.white,
                                  size: isTv ? 20 : 18,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Text(
                                widget.title,
                                style: TextStyle(
                                  fontSize: isTv ? 20 : 15.5,
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                  shadows: const [
                                    Shadow(
                                      color: Colors.black,
                                      blurRadius: 8,
                                    ),
                                  ],
                                ),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            if (widget.movieId != null &&
                                widget.movieId!.trim().isNotEmpty) ...[
                              const SizedBox(width: 10),
                              ValueListenableBuilder<Set<String>>(
                                valueListenable: MyListStore.savedIds,
                                builder: (context, savedSet, _) {
                                  final isFav = savedSet.contains(widget.movieId);
                                  return ScaleTap(
                                    onTap: () {
                                      _revealControlsTemporarily();
                                      MyListStore.toggleSaved(
                                        context,
                                        widget.movieId,
                                        title: widget.movieTitle ?? widget.title,
                                        posterUrl: widget.posterUrl,
                                      );
                                    },
                                    showFocusRing: true,
                                    focusBorderRadius: 24,
                                    child: Container(
                                      width: isTv ? 44 : 38,
                                      height: isTv ? 44 : 38,
                                      decoration: BoxDecoration(
                                        color: isFav
                                            ? const Color(0x40E50914)
                                            : const Color(0x99000000),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                          color: isFav
                                              ? kNetflixRed
                                              : Colors.white24,
                                          width: 1,
                                        ),
                                      ),
                                      child: Icon(
                                        isFav
                                            ? Icons.favorite_rounded
                                            : Icons.favorite_border_rounded,
                                        color: isFav ? kNetflixRed : Colors.white,
                                        size: isTv ? 22 : 19,
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                // Trung tâm OSD thông báo thao tác Remote (Tua ±10s / Phát / Tạm dừng)
                if (_osdActionLabel != null && _osdActionIcon != null)
                  Center(
                    child: IgnorePointer(
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 24,
                          vertical: 14,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xCC0D0D12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              _osdActionIcon,
                              color: kNetflixRed,
                              size: 28,
                            ),
                            const SizedBox(width: 10),
                            Text(
                              _osdActionLabel!,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                // Thanh gợi ý phím điều khiển Remote dưới đáy trên Android TV
                if (isTv)
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _showControls ? 1.0 : 0.0,
                        duration: const Duration(milliseconds: 260),
                        child: Container(
                          padding: const EdgeInsets.fromLTRB(32, 28, 32, 20),
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [Colors.transparent, Color(0xD9000000)],
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                            ),
                          ),
                          child: const Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _TvRemoteHintChip(
                                keyLabel: 'OK / ⏯',
                                actionLabel: 'Phát • Tạm dừng',
                              ),
                              SizedBox(width: 18),
                              _TvRemoteHintChip(
                                keyLabel: '◀ / ▶',
                                actionLabel: 'Tua ±10 giây',
                              ),
                              SizedBox(width: 18),
                              _TvRemoteHintChip(
                                keyLabel: 'BACK',
                                actionLabel: 'Quay lại',
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                if (_isLoading)
                  const Center(
                    child: CircularProgressIndicator(
                      color: kNetflixRed,
                      strokeWidth: 2.5,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TvRemoteHintChip extends StatelessWidget {
  final String keyLabel;
  final String actionLabel;

  const _TvRemoteHintChip({
    required this.keyLabel,
    required this.actionLabel,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(5),
            border: Border.all(color: Colors.white30, width: 1),
          ),
          child: Text(
            keyLabel,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
            ),
          ),
        ),
        const SizedBox(width: 7),
        Text(
          actionLabel,
          style: const TextStyle(
            color: Color(0xFFD4D4DC),
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
