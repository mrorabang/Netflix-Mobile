import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:netflix_clone/core/watch_party/watch_party_config.dart';
import 'package:netflix_clone/domain/watch_party/models/watch_party_models.dart';
import 'package:netflix_clone/infrastructure/local_storage/local_user_store.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

/// Ban info pushed by WatchPartyServer when a device or IP is blocked.
class DeviceBanInfo {
  final String reason;
  final int? expiresAt;
  final String? banType;

  const DeviceBanInfo({
    required this.reason,
    this.expiresAt,
    this.banType,
  });
}

/// Singleton Socket.IO & REST client for Watch Party.
class WatchPartyService {
  WatchPartyService._internal();
  static final WatchPartyService instance = WatchPartyService._internal();

  io.Socket? _socket;
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: 5000,
      receiveTimeout: 5000,
    ),
  );

  String? _userId;
  String? _username;
  String? _activeRoomId;
  String? _activeRoomPasscode;
  String? _pendingDeepLinkRoomId;
  final List<Map<String, dynamic>> _earlyVoiceSignals = [];
  Timer? _pingTimer;
  Timer? _keepAliveTimer;

  int _rttMs = 60;
  int _clockOffsetMs = 0;
  bool _isConnected = false;

  int get rttMs => _rttMs;
  int get clockOffsetMs => _clockOffsetMs;
  int get serverNowMs =>
      DateTime.now().millisecondsSinceEpoch + _clockOffsetMs;
  bool get isConnected => _isConnected;
  String? get activeRoomId => _activeRoomId;

  // Stream controllers for Watch Party events
  final _connectionController = StreamController<bool>.broadcast();
  final _deepLinkRoomController = StreamController<String>.broadcast();
  final _lobbyRoomsController =
      StreamController<List<WatchPartyRoom>>.broadcast();
  final _roomStateController = StreamController<WatchPartyRoom>.broadcast();
  final _syncPlayerController = StreamController<SyncPlayerEvent>.broadcast();
  final _movieChangedController =
      StreamController<MovieChangedEvent>.broadcast();
  final _moderationAppliedController =
      StreamController<ModerationAppliedEvent>.broadcast();
  final _userVoiceStateController =
      StreamController<UserVoiceStateEvent>.broadcast();
  final _newMessageController =
      StreamController<WatchPartyMessage>.broadcast();
  final _roomErrorController = StreamController<RoomErrorEvent>.broadcast();
  final _roomCreatedController = StreamController<WatchPartyRoom>.broadcast();
  final _hostMigratedController =
      StreamController<HostMigratedEvent>.broadcast();
  final _userJoinedController =
      StreamController<WatchPartyMember>.broadcast();
  final _userLeftController = StreamController<String>.broadcast();
  final _voiceSignalController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _voicePeerDisconnectController =
      StreamController<Map<String, dynamic>>.broadcast();
  final _roomVisibilityChangedController =
      StreamController<RoomVisibilityChangedEvent>.broadcast();
  final _banController = StreamController<DeviceBanInfo?>.broadcast();
  DeviceBanInfo? _currentBan;
  bool _isTvDevice = false;

  Stream<bool> get connectionStream => _connectionController.stream;
  Stream<DeviceBanInfo?> get banStream => _banController.stream;
  DeviceBanInfo? get currentBan => _currentBan;
  Stream<String> get deepLinkRoomStream => _deepLinkRoomController.stream;
  String? get activeRoomPasscode => _activeRoomPasscode;

  String? consumePendingDeepLinkRoomId() {
    final id = _pendingDeepLinkRoomId;
    _pendingDeepLinkRoomId = null;
    return id;
  }

  List<Map<String, dynamic>> drainEarlyVoiceSignals(String roomId) {
    final target = roomId.trim().toUpperCase();
    final matched = <Map<String, dynamic>>[];
    _earlyVoiceSignals.removeWhere((item) {
      final itemRoom = (item['roomId'] ?? '').toString().trim().toUpperCase();
      if (itemRoom.isEmpty || itemRoom == target) {
        matched.add(item);
        return true;
      }
      return false;
    });
    if (matched.isNotEmpty) {
      debugPrint(
        '[Voice][Service] Drained ${matched.length} early VOICE_SIGNAL(s) for room $target',
      );
    }
    return matched;
  }

  static String? extractRoomIdFromLink(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return null;
    final uri = Uri.tryParse(rawUrl.trim());
    if (uri == null) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    // netlich://watch-party/ROOMID
    if (uri.scheme == 'netlich' && uri.host == 'watch-party' && segments.isNotEmpty) {
      return segments.first.toUpperCase();
    }
    // https://.../join/ROOMID or https://.../watch-party/ROOMID
    for (int i = 0; i < segments.length - 1; i++) {
      final seg = segments[i].toLowerCase();
      if (seg == 'join' || seg == 'watch-party') {
        return segments[i + 1].toUpperCase();
      }
    }
    return null;
  }

  void handleIncomingDeepLink(String? rawUrl) {
    final roomId = extractRoomIdFromLink(rawUrl);
    if (roomId == null || roomId.isEmpty) return;
    _pendingDeepLinkRoomId = roomId;
    _deepLinkRoomController.add(roomId);
  }
  Stream<List<WatchPartyRoom>> get lobbyRoomsStream =>
      _lobbyRoomsController.stream;
  Stream<WatchPartyRoom> get roomStateStream => _roomStateController.stream;
  Stream<SyncPlayerEvent> get syncPlayerStream => _syncPlayerController.stream;
  Stream<MovieChangedEvent> get movieChangedStream =>
      _movieChangedController.stream;
  Stream<ModerationAppliedEvent> get moderationAppliedStream =>
      _moderationAppliedController.stream;
  Stream<UserVoiceStateEvent> get userVoiceStateStream =>
      _userVoiceStateController.stream;
  Stream<WatchPartyMessage> get newMessageStream =>
      _newMessageController.stream;
  Stream<RoomErrorEvent> get roomErrorStream => _roomErrorController.stream;
  Stream<WatchPartyRoom> get roomCreatedStream => _roomCreatedController.stream;
  Stream<HostMigratedEvent> get hostMigratedStream =>
      _hostMigratedController.stream;
  Stream<WatchPartyMember> get userJoinedStream => _userJoinedController.stream;
  Stream<String> get userLeftStream => _userLeftController.stream;
  Stream<Map<String, dynamic>> get voiceSignalStream =>
      _voiceSignalController.stream;
  Stream<Map<String, dynamic>> get voicePeerDisconnectStream =>
      _voicePeerDisconnectController.stream;
  Stream<RoomVisibilityChangedEvent> get roomVisibilityChangedStream =>
      _roomVisibilityChangedController.stream;

  /// Returns a stable userId persisted for this device.
  String getOrCreateUserId() {
    if (_userId != null && _userId!.isNotEmpty) return _userId!;
    if (LocalUserStore.instance.isInitialized) {
      _userId = LocalUserStore.instance.getOrCreateDeviceUserId();
    } else {
      final rand = Random.secure();
      final suffix = List.generate(
        8,
        (_) => rand.nextInt(36).toRadixString(36),
      ).join();
      _userId = 'mob_$suffix';
    }
    final savedName = LocalUserStore.instance.displayName;
    if (savedName != null && savedName.isNotEmpty) {
      _username = savedName;
    } else {
      final short = _userId!.length >= 8
          ? _userId!.substring(4, 8).toUpperCase()
          : _userId!.toUpperCase();
      _username ??= 'Khán giả $short';
    }
    return _userId!;
  }

  String get username {
    final savedName = LocalUserStore.instance.displayName;
    if (savedName != null && savedName.isNotEmpty) {
      _username = savedName;
      return savedName;
    }
    getOrCreateUserId();
    return _username ?? 'Khán giả';
  }

  void sendDeviceHello({bool? isTv}) {
    if (isTv != null) _isTvDevice = isTv;
    if (_socket == null || !_isConnected) return;
    final platform = _isTvDevice
        ? 'tv'
        : (defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android');
    final model = _isTvDevice
        ? 'Android TV'
        : (defaultTargetPlatform == TargetPlatform.iOS ? 'iOS Device' : 'Android Device');
    _socket!.emit('DEVICE_HELLO', {
      'deviceId': getOrCreateUserId(),
      'username': username,
      'platform': platform,
      'deviceModel': model,
    });
  }

  void sendDeviceActivity({
    required String status,
    String? movieSlug,
    String? movieTitle,
    String? episodeName,
    String? posterUrl,
    int? currentTimeSec,
    int? durationSec,
  }) {
    if (_socket == null || !_isConnected) return;
    _socket!.emit('DEVICE_ACTIVITY', {
      'deviceId': getOrCreateUserId(),
      'username': username,
      'status': status,
      if (movieSlug != null) 'movieSlug': movieSlug,
      if (movieTitle != null) 'movieTitle': movieTitle,
      if (episodeName != null) 'episodeName': episodeName,
      if (posterUrl != null) 'posterUrl': posterUrl,
      if (currentTimeSec != null) 'currentTimeSec': currentTimeSec,
      if (durationSec != null) 'durationSec': durationSec,
    });
  }

  set username(String value) {
    final trimmed = value.trim();
    if (trimmed.isNotEmpty) {
      _username = trimmed;
      if (LocalUserStore.instance.isInitialized) {
        LocalUserStore.instance.setDisplayName(trimmed);
      }
    }
  }

  void setActiveRoomId(String? roomId) {
    _activeRoomId = roomId;
  }

  /// Connects (or reuses existing connection) to the Watch Party Socket.IO server.
  void connect({String? serverUrl}) {
    final targetUrl = serverUrl ?? WatchPartyConfig.serverUrl;
    if (_socket != null) {
      if (!_socket!.connected) {
        _socket!.connect();
      }
      return;
    }

    getOrCreateUserId();
    final socket = io.io(
      targetUrl,
      io.OptionBuilder()
          .setTransports(['websocket', 'polling'])
          .disableAutoConnect()
          .enableReconnection()
          .setReconnectionAttempts(999)
          .setReconnectionDelay(1500)
          .build(),
    );

    socket.onConnect((_) {
      _isConnected = true;
      _connectionController.add(true);
      _sendPingSync();
      _startPingTimer();
      _startHttpKeepAliveTimer();
      sendDeviceHello(isTv: _isTvDevice);
      // Tự động rejoin phòng nếu socket vừa reconnect (tránh bị out sau 15-20 phút)
      if (_activeRoomId != null && _activeRoomId!.isNotEmpty) {
        socket.emit('JOIN_ROOM', {
          'userId': getOrCreateUserId(),
          'username': username,
          'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
          'roomId': _activeRoomId,
          if (_activeRoomPasscode != null && _activeRoomPasscode!.isNotEmpty)
            'passcode': _activeRoomPasscode,
        });
      }
      fetchLobbyRooms();
    });

    socket.on('USER_BANNED', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        _currentBan = DeviceBanInfo(
          reason: (map['reason'] ?? 'Thiết bị của bạn đã bị tạm chặn').toString(),
          expiresAt: (map['expiresAt'] as num?)?.toInt(),
          banType: map['banType']?.toString(),
        );
        _banController.add(_currentBan);
      }
    });

    socket.onDisconnect((_) {
      _isConnected = false;
      _connectionController.add(false);
      _pingTimer?.cancel();
      _keepAliveTimer?.cancel();
    });

    socket.onConnectError((err) {
      debugPrint('[WatchParty] Connect error: $err');
      _isConnected = false;
      _connectionController.add(false);
    });

    socket.on('PONG_SYNC', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final sentAt = (map['clientSentAt'] as num?)?.toInt() ?? 0;
        final serverTs = (map['serverTimestamp'] as num?)?.toInt() ?? 0;
        final receivedAt = DateTime.now().millisecondsSinceEpoch;
        if (sentAt > 0 && serverTs > 0) {
          final res = WatchPartySyncMath.calculateClockSkewAndRtt(
            clientSentAtMs: sentAt,
            clientReceivedAtMs: receivedAt,
            serverTimestampMs: serverTs,
          );
          _rttMs = res.rttMs;
          _clockOffsetMs = res.clockOffsetMs;
        }
      }
    });

    socket.on('PING_SYNC', (data) {
      // Some servers reply on PING_SYNC instead of PONG_SYNC
      if (data is Map && data.containsKey('serverTimestamp')) {
        final map = Map<String, dynamic>.from(data);
        final sentAt = (map['clientSentAt'] as num?)?.toInt() ?? 0;
        final serverTs = (map['serverTimestamp'] as num?)?.toInt() ?? 0;
        final receivedAt = DateTime.now().millisecondsSinceEpoch;
        if (sentAt > 0 && serverTs > 0) {
          final res = WatchPartySyncMath.calculateClockSkewAndRtt(
            clientSentAtMs: sentAt,
            clientReceivedAtMs: receivedAt,
            serverTimestampMs: serverTs,
          );
          _rttMs = res.rttMs;
          _clockOffsetMs = res.clockOffsetMs;
        }
      }
    });

    socket.on('LOBBY_ROOMS', (data) {
      final rooms = _parseRoomList(data);
      _lobbyRoomsController.add(rooms);
    });

    socket.on('ROOM_CREATED', (data) {
      if (data is Map) {
        final room = WatchPartyRoom.fromJson(Map<String, dynamic>.from(data));
        _activeRoomId = room.roomId;
        _roomCreatedController.add(room);
      }
    });

    socket.on('ROOM_STATE', (data) {
      if (data is Map) {
        final room = WatchPartyRoom.fromJson(Map<String, dynamic>.from(data));
        _activeRoomId = room.roomId;
        _roomStateController.add(room);
      }
    });

    socket.on('SYNC_PLAYER', (data) {
      if (data is Map) {
        _syncPlayerController.add(
          SyncPlayerEvent.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });

    socket.on('MOVIE_CHANGED', (data) {
      if (data is Map) {
        _movieChangedController.add(
          MovieChangedEvent.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });

    socket.on('MODERATION_APPLIED', (data) {
      if (data is Map) {
        final event =
            ModerationAppliedEvent.fromJson(Map<String, dynamic>.from(data));
        if (event.action == 'KICK' && event.targetUserId == _userId) {
          _activeRoomId = null;
        }
        _moderationAppliedController.add(event);
      }
    });

    socket.on('USER_VOICE_STATE', (data) {
      if (data is Map) {
        _userVoiceStateController.add(
          UserVoiceStateEvent.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });

    socket.on('NEW_MESSAGE', (data) {
      if (data is Map) {
        _newMessageController.add(
          WatchPartyMessage.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });

    socket.on('ROOM_ERROR', (data) {
      if (data is Map) {
        _roomErrorController.add(
          RoomErrorEvent.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });

    socket.on('HOST_MIGRATED', (data) {
      if (data is Map) {
        _hostMigratedController.add(
          HostMigratedEvent.fromJson(Map<String, dynamic>.from(data)),
        );
      }
    });

    socket.on('USER_JOINED', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final memberJson = map['member'] is Map
            ? Map<String, dynamic>.from(map['member'] as Map)
            : map;
        _userJoinedController.add(WatchPartyMember.fromJson(memberJson));
      }
    });

    socket.on('USER_LEFT', (data) {
      if (data is Map) {
        final uid = (data['userId'] ?? '').toString();
        if (uid.isNotEmpty) _userLeftController.add(uid);
      }
    });

    socket.on('VOICE_SIGNAL', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final sigType = (map['signal'] is Map ? map['signal']['type'] : '') ?? '';
        final fromId = (map['fromUserId'] ?? '').toString();
        if (!_voiceSignalController.hasListener) {
          _earlyVoiceSignals.add(map);
          if (_earlyVoiceSignals.length > 60) {
            _earlyVoiceSignals.removeAt(0);
          }
          debugPrint(
            '[Voice][Service] Buffered early VOICE_SIGNAL ($sigType) from=$fromId (total=${_earlyVoiceSignals.length})',
          );
        } else {
          _voiceSignalController.add(map);
        }
      }
    });

    socket.on('VOICE_PEER_DISCONNECT', (data) {
      if (data is Map) {
        final map = Map<String, dynamic>.from(data);
        final uid = (map['userId'] ?? '').toString();
        if (uid.isNotEmpty) {
          _voicePeerDisconnectController.add({
            'userId': uid,
            'reason': (map['reason'] ?? '').toString(),
          });
        }
      }
    });

    socket.on('ROOM_VISIBILITY_CHANGED', (data) {
      if (data is Map) {
        final ev = RoomVisibilityChangedEvent.fromJson(
          Map<String, dynamic>.from(data),
        );
        if (!ev.isPrivate &&
            _activeRoomId != null &&
            ev.roomId.toUpperCase() == _activeRoomId!.toUpperCase()) {
          _activeRoomPasscode = null;
        }
        _roomVisibilityChangedController.add(ev);
      }
    });

    _socket = socket;
    socket.connect();
  }

  void reconnectWithUrl(String newUrl) {
    WatchPartyConfig.setServerUrl(newUrl);
    _pingTimer?.cancel();
    _socket?.dispose();
    _socket = null;
    _isConnected = false;
    connect(serverUrl: newUrl);
  }

  void _startPingTimer() {
    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _sendPingSync();
    });
  }

  void _sendPingSync() {
    if (_socket?.connected != true) return;
    _socket?.emit('PING_SYNC', {
      'clientSentAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  List<WatchPartyRoom> _parseRoomList(dynamic data) {
    final list = <WatchPartyRoom>[];
    final raw = data is Map ? (data['rooms'] ?? data['data'] ?? []) : data;
    if (raw is List) {
      for (final item in raw) {
        if (item is Map) {
          list.add(WatchPartyRoom.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }
    return list;
  }

  /// Fetches public rooms via socket and/or REST fallback.
  Future<List<WatchPartyRoom>> fetchLobbyRooms() async {
    if (_socket?.connected == true) {
      _socket?.emit('GET_LOBBY_ROOMS');
    }
    try {
      final resp = await _dio.get('${WatchPartyConfig.serverUrl}/api/rooms/public');
      if (resp.statusCode == 200) {
        final rooms = _parseRoomList(resp.data);
        _lobbyRoomsController.add(rooms);
        return rooms;
      }
    } catch (e) {
      debugPrint('[WatchParty] REST lobby fetch fallback error: $e');
    }
    return [];
  }

  void _startHttpKeepAliveTimer() {
    _keepAliveTimer?.cancel();
    // Ping HTTP /health mỗi 4 phút khi đang trong phòng để Render free-tier không ngủ/rớt kết nối
    _keepAliveTimer = Timer.periodic(const Duration(minutes: 4), (_) {
      if (_activeRoomId == null || _activeRoomId!.isEmpty) return;
      _dio.get('${WatchPartyConfig.serverUrl}/health').catchError((_) => Response(
            requestOptions: RequestOptions(path: '/health'),
            statusCode: 0,
          ));
    });
  }

  void createRoom({
    required String movieId,
    String? episodeId,
    required String movieTitle,
    required String posterUrl,
    required String streamUrl,
    required String roomName,
    required String visibility,
    String? passcode,
    bool forceCloseOldRoom = false,
  }) {
    _activeRoomPasscode =
        (passcode != null && passcode.isNotEmpty) ? passcode : null;
    connect();
    _socket?.emit('CREATE_ROOM', {
      'userId': getOrCreateUserId(),
      'username': username,
      'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      'movieId': movieId,
      if (episodeId != null) 'episodeId': episodeId,
      'movieTitle': movieTitle,
      'posterUrl': posterUrl,
      'streamUrl': streamUrl,
      'roomName': roomName,
      'visibility': visibility,
      if (passcode != null && passcode.isNotEmpty) 'passcode': passcode,
      if (forceCloseOldRoom) 'forceCloseOldRoom': true,
    });
  }

  void joinRoom({
    required String roomId,
    String? passcode,
  }) {
    _activeRoomId = roomId;
    if (passcode != null && passcode.isNotEmpty) {
      _activeRoomPasscode = passcode;
    }
    connect();
    _socket?.emit('JOIN_ROOM', {
      'userId': getOrCreateUserId(),
      'username': username,
      'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
      'roomId': roomId,
      if (passcode != null && passcode.isNotEmpty) 'passcode': passcode,
    });
  }

  void leaveRoom(String roomId) {
    _socket?.emit('LEAVE_ROOM', {
      'roomId': roomId,
      'userId': getOrCreateUserId(),
    });
    if (_activeRoomId == roomId) {
      _activeRoomId = null;
      _activeRoomPasscode = null;
    }
    _earlyVoiceSignals.clear();
  }

  void emitPlayerEvent({
    required String roomId,
    required String type,
    required double currentTime,
  }) {
    _socket?.emit('PLAYER_EVENT', {
      'roomId': roomId,
      'type': type,
      'currentTime': currentTime,
      'clientTimestamp': serverNowMs,
    });
  }

  void emitHostHeartbeat({
    required String roomId,
    required double currentTime,
    required bool isPlaying,
  }) {
    _socket?.emit('HOST_HEARTBEAT', {
      'roomId': roomId,
      'currentTime': currentTime,
      'isPlaying': isPlaying,
      'serverSyncedTime': serverNowMs,
    });
  }

  void emitHostChangeMovie({
    required String roomId,
    required String newMovieId,
    String? episodeId,
    required String movieTitle,
    required String posterUrl,
    required String streamUrl,
  }) {
    _socket?.emit('HOST_CHANGE_MOVIE', {
      'roomId': roomId,
      'newMovieId': newMovieId,
      if (episodeId != null) 'episodeId': episodeId,
      'movieTitle': movieTitle,
      'posterUrl': posterUrl,
      'streamUrl': streamUrl,
    });
  }

  void emitHostModeration({
    required String roomId,
    required String targetUserId,
    required String action,
  }) {
    _socket?.emit('HOST_MODERATION', {
      'roomId': roomId,
      'targetUserId': targetUserId,
      'action': action,
    });
  }

  /// Returns `null` on success, or an error message string on failure.
  Future<String?> emitHostUpdateVisibility({
    required String roomId,
    required String visibility,
    String? passcode,
  }) async {
    final socket = _socket;
    if (socket == null || !socket.connected) {
      return 'Chưa kết nối tới máy chủ Watch Party.';
    }
    final completer = Completer<String?>();
    final payload = {
      'roomId': roomId,
      'visibility': visibility,
      if (visibility == 'PRIVATE' && passcode != null && passcode.isNotEmpty)
        'passcode': passcode,
    };
    socket.emitWithAck(
      'HOST_UPDATE_VISIBILITY',
      payload,
      ack: (res) {
        if (completer.isCompleted) return;
        if (res is Map && res['error'] is Map) {
          final errMsg = (res['error']['message'] ??
                  'Không thể cập nhật chế độ phòng.')
              .toString();
          completer.complete(errMsg);
          return;
        }
        if (_activeRoomId != null &&
            _activeRoomId!.toUpperCase() == roomId.toUpperCase()) {
          _activeRoomPasscode =
              (visibility == 'PRIVATE' && passcode != null && passcode.isNotEmpty)
                  ? passcode
                  : null;
        }
        completer.complete(null);
      },
    );
    return completer.future.timeout(
      const Duration(seconds: 6),
      onTimeout: () => 'Hết thời gian chờ phản hồi từ máy chủ.',
    );
  }

  void emitChatMessage({
    required String roomId,
    required String content,
    String type = 'TEXT',
  }) {
    _socket?.emit('CHAT_MESSAGE', {
      'roomId': roomId,
      'content': content,
      'type': type,
    });
  }

  void emitVoiceState({
    required String roomId,
    required bool isMuted,
    required bool isSpeaking,
  }) {
    _socket?.emit('VOICE_STATE', {
      'roomId': roomId,
      'isMuted': isMuted,
      'isSpeaking': isSpeaking,
    });
  }

  void emitVoiceSignal({
    required String roomId,
    required String targetUserId,
    required Map<String, dynamic> signal,
  }) {
    _socket?.emit('VOICE_SIGNAL', {
      'roomId': roomId,
      'targetUserId': targetUserId,
      'signal': signal,
    });
  }
}
