import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/user_model.dart';
import 'signaling_service.dart';
import 'webrtc_service.dart';

class AppController extends ChangeNotifier {
  AppController() {
    _bindStreams();
  }

  static const _prefUserId = 'user_id';
  static const _prefName = 'display_name';
  static const _prefColor = 'avatar_color';
  static const _prefServerUrl = 'server_url';

  final SignalingService _signaling = SignalingService();
  final WebRtcService webrtc = WebRtcService();
  final Uuid _uuid = const Uuid();

  StreamSubscription<Map<String, dynamic>>? _msgSub;
  StreamSubscription<bool>? _connSub;
  Timer? _callDurationTimer;
  Timer? _reconnectTimer;

  bool _manualLogout = false;
  bool isInitialized = false;

  String userId = '';
  String displayName = '';
  String avatarColor = kAvatarPalette.first;
  String serverUrl = SignalingService.defaultServerUrl;

  ConnectionStatus connectionStatus = ConnectionStatus.disconnected;
  String? lastError;
  String? statusBanner;

  List<PeerUser> onlineUsers = [];
  final Map<String, List<ChatMessage>> _chats = {};
  final Map<String, int> _unreadCounts = {};
  String? openChatPeerId;

  CallSession? activeCall;
  Duration callDuration = Duration.zero;
  bool hasRemoteVideo = false;

  bool get isLoggedIn =>
      displayName.isNotEmpty && connectionStatus == ConnectionStatus.connected;

  List<PeerUser> get otherUsers =>
      onlineUsers.where((u) => u.userId != userId).toList();

  int unreadCountFor(String peerId) => _unreadCounts[peerId] ?? 0;

  List<ChatMessage> messagesFor(String peerId) =>
      List.unmodifiable(_chats[peerId] ?? const []);

  void _bindStreams() {
    _msgSub = _signaling.messages.listen(_handleServerMessage);
    _connSub = _signaling.connectionChanges.listen((connected) {
      if (!connected && !_manualLogout && displayName.isNotEmpty) {
        connectionStatus = ConnectionStatus.disconnected;
        notifyListeners();
        _scheduleReconnect();
      }
    });

    webrtc.onIceCandidate = (candidate) {
      final call = activeCall;
      if (call == null) return;
      _signaling.sendIceCandidate(
        to: call.peerId,
        callId: call.callId,
        candidate: {
          'candidate': candidate.candidate,
          'sdpMid': candidate.sdpMid,
          'sdpMLineIndex': candidate.sdpMLineIndex,
        },
      );
    };

    webrtc.onRemoteStreamChanged = () {
      hasRemoteVideo = true;
      notifyListeners();
    };

    webrtc.onConnectionState = (state) {
      if (state == RTCPeerConnectionState.RTCPeerConnectionStateConnected) {
        final call = activeCall;
        if (call != null && call.phase != CallPhase.active) {
          activeCall = call.copyWith(
            phase: CallPhase.active,
            startedAt: DateTime.now(),
          );
          _startCallTimer();
          notifyListeners();
        }
      } else if (state == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        statusBanner = 'تعذر إتمام اتصال المكالمة عبر الشبكة';
        endCall(notifyPeer: true);
      }
    };
  }

  Future<void> loadSavedProfile() async {
    final prefs = await SharedPreferences.getInstance();
    userId = prefs.getString(_prefUserId) ?? _uuid.v4().substring(0, 8);
    displayName = prefs.getString(_prefName) ?? '';
    avatarColor = prefs.getString(_prefColor) ?? kAvatarPalette.first;
    final savedUrl = prefs.getString(_prefServerUrl);
    if (savedUrl == null ||
        savedUrl.trim().isEmpty ||
        savedUrl.trim() == 'ws://10.0.2.2:8080') {
      serverUrl = SignalingService.defaultServerUrl;
    } else {
      serverUrl = savedUrl;
    }
    isInitialized = true;
    notifyListeners();
  }

  Future<bool> connectAndLogin({
    required String name,
    required String url,
    required String color,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      lastError = 'يرجى إدخال اسم العرض';
      notifyListeners();
      return false;
    }

    _manualLogout = false;
    _reconnectTimer?.cancel();
    lastError = null;
    displayName = cleanName;
    avatarColor = color;
    serverUrl = SignalingService.normalizeUrl(url);
    if (userId.isEmpty) {
      userId = _uuid.v4().substring(0, 8);
    }

    connectionStatus = ConnectionStatus.connecting;
    notifyListeners();

    try {
      await _signaling.connect(serverUrl);
      _signaling.register(
        userId: userId,
        name: displayName,
        avatarColor: avatarColor,
      );

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefUserId, userId);
      await prefs.setString(_prefName, displayName);
      await prefs.setString(_prefColor, avatarColor);
      await prefs.setString(_prefServerUrl, serverUrl);
      return true;
    } catch (_) {
      connectionStatus = ConnectionStatus.error;
      lastError =
          'تعذر الاتصال بالخادم ($serverUrl). تأكد من تشغيل الخادم وصحة العنوان.';
      notifyListeners();
      return false;
    }
  }

  Future<bool> updateProfile({
    required String name,
    required String color,
    String? newServerUrl,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) {
      statusBanner = 'يرجى إدخال اسم عرض صالح';
      notifyListeners();
      return false;
    }

    final normalizedUrl = newServerUrl != null && newServerUrl.trim().isNotEmpty
        ? SignalingService.normalizeUrl(newServerUrl)
        : serverUrl;
    final serverChanged = normalizedUrl != serverUrl;

    displayName = cleanName;
    avatarColor = color;
    serverUrl = normalizedUrl;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefUserId, userId);
    await prefs.setString(_prefName, displayName);
    await prefs.setString(_prefColor, avatarColor);
    await prefs.setString(_prefServerUrl, serverUrl);

    if (serverChanged) {
      final ok = await connectAndLogin(
        name: displayName,
        url: serverUrl,
        color: avatarColor,
      );
      if (ok) {
        statusBanner = 'تم تحديث الإعدادات وإعادة الاتصال بالخادم';
        notifyListeners();
      }
      return ok;
    }

    if (connectionStatus == ConnectionStatus.connected &&
        _signaling.isConnected) {
      _signaling.register(
        userId: userId,
        name: displayName,
        avatarColor: avatarColor,
      );
    }

    statusBanner = 'تم حفظ الملف الشخصي بنجاح';
    notifyListeners();
    return true;
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(const Duration(seconds: 4), () async {
      if (_manualLogout || displayName.isEmpty) return;
      if (connectionStatus == ConnectionStatus.connected) return;
      connectionStatus = ConnectionStatus.connecting;
      notifyListeners();
      try {
        await _signaling.connect(serverUrl);
        _signaling.register(
          userId: userId,
          name: displayName,
          avatarColor: avatarColor,
        );
      } catch (_) {
        connectionStatus = ConnectionStatus.disconnected;
        notifyListeners();
        _scheduleReconnect();
      }
    });
  }

  Future<void> logout() async {
    _manualLogout = true;
    _reconnectTimer?.cancel();
    await endCall(notifyPeer: true);
    await _signaling.disconnect();
    onlineUsers = [];
    connectionStatus = ConnectionStatus.disconnected;
    notifyListeners();
  }

  void clearBanner() {
    statusBanner = null;
    notifyListeners();
  }

  void setOpenChatPeer(String? peerId) {
    openChatPeerId = peerId;
    if (peerId != null) {
      _unreadCounts[peerId] = 0;
      notifyListeners();
    }
  }

  void sendChatMessage(String peerId, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final id = _uuid.v4();
    final msg = ChatMessage(
      id: id,
      fromId: userId,
      toId: peerId,
      text: trimmed,
      timestamp: DateTime.now(),
      isMine: true,
      delivered: false,
    );
    _chats.putIfAbsent(peerId, () => []).add(msg);
    _signaling.sendChat(id: id, to: peerId, text: trimmed);
    notifyListeners();
  }

  Future<bool> _ensurePermissions({required bool isVideo}) async {
    final mic = await Permission.microphone.request();
    if (!mic.isGranted) {
      statusBanner = 'يرجى السماح بصلاحية الميكروفون لإجراء المكالمة';
      notifyListeners();
      return false;
    }

    if (isVideo) {
      final cam = await Permission.camera.request();
      if (!cam.isGranted) {
        statusBanner = 'يرجى السماح بصلاحية الكاميرا لمكالمة الفيديو';
        notifyListeners();
        return false;
      }
    }
    return true;
  }

  Future<void> startCall(PeerUser peer, {required bool isVideo}) async {
    if (activeCall != null) return;
    if (peer.busy) {
      statusBanner = '${peer.name} مشغول بمكالمة أخرى حالياً';
      notifyListeners();
      return;
    }

    final ok = await _ensurePermissions(isVideo: isVideo);
    if (!ok) return;

    final callId = _uuid.v4();
    hasRemoteVideo = false;
    callDuration = Duration.zero;
    activeCall = CallSession(
      callId: callId,
      peerId: peer.userId,
      peerName: peer.name,
      peerColor: peer.avatarColor,
      isVideo: isVideo,
      isIncoming: false,
      phase: CallPhase.outgoing,
    );
    notifyListeners();

    try {
      await webrtc.initCall(isVideo: isVideo);
      _signaling.inviteCall(
        to: peer.userId,
        callId: callId,
        isVideo: isVideo,
      );
    } catch (_) {
      statusBanner = 'تعذر تشغيل الميكروفون أو الكاميرا';
      await endCall(notifyPeer: false);
    }
  }

  Future<void> acceptIncomingCall() async {
    final call = activeCall;
    if (call == null || call.phase != CallPhase.incoming) return;

    final ok = await _ensurePermissions(isVideo: call.isVideo);
    if (!ok) {
      rejectIncomingCall();
      return;
    }

    hasRemoteVideo = false;
    callDuration = Duration.zero;
    activeCall = call.copyWith(phase: CallPhase.connecting);
    notifyListeners();

    try {
      await webrtc.initCall(isVideo: call.isVideo);
      _signaling.acceptCall(to: call.peerId, callId: call.callId);
    } catch (_) {
      statusBanner = 'تعذر قبول المكالمة بسبب الوسائط';
      rejectIncomingCall();
    }
  }

  void rejectIncomingCall() {
    final call = activeCall;
    if (call == null) return;
    _signaling.rejectCall(to: call.peerId, callId: call.callId);
    _resetCallState();
  }

  Future<void> endCall({bool notifyPeer = true}) async {
    final call = activeCall;
    if (call != null && notifyPeer) {
      _signaling.hangupCall(to: call.peerId, callId: call.callId);
    }
    await webrtc.closeCall();
    _resetCallState();
  }

  void _resetCallState() {
    _callDurationTimer?.cancel();
    _callDurationTimer = null;
    callDuration = Duration.zero;
    hasRemoteVideo = false;
    activeCall = null;
    notifyListeners();
  }

  void _startCallTimer() {
    _callDurationTimer?.cancel();
    _callDurationTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      callDuration += const Duration(seconds: 1);
      notifyListeners();
    });
  }

  void toggleMute() {
    webrtc.toggleMute();
    notifyListeners();
  }

  void toggleCamera() {
    webrtc.toggleCamera();
    notifyListeners();
  }

  Future<void> switchCamera() async {
    await webrtc.switchCamera();
    notifyListeners();
  }

  Future<void> toggleSpeaker() async {
    await webrtc.toggleSpeaker();
    notifyListeners();
  }

  Future<void> _handleServerMessage(Map<String, dynamic> msg) async {
    final type = msg['type'] as String?;
    switch (type) {
      case 'registered':
        connectionStatus = ConnectionStatus.connected;
        lastError = null;
        webrtc.updateIceServers(msg['iceServers']);
        _updateUsers(msg['users']);
        notifyListeners();
        break;

      case 'presence':
        _updateUsers(msg['users']);
        notifyListeners();
        break;

      case 'chat':
        final fromId = (msg['from'] ?? '').toString();
        final text = (msg['text'] ?? '').toString();
        final id = (msg['id'] ?? _uuid.v4()).toString();
        final ts = msg['timestamp'] is int
            ? DateTime.fromMillisecondsSinceEpoch(msg['timestamp'] as int)
            : DateTime.now();

        _chats.putIfAbsent(fromId, () => []).add(
              ChatMessage(
                id: id,
                fromId: fromId,
                toId: userId,
                text: text,
                timestamp: ts,
                isMine: false,
                delivered: true,
              ),
            );
        if (openChatPeerId != fromId) {
          _unreadCounts[fromId] = (_unreadCounts[fromId] ?? 0) + 1;
        }
        notifyListeners();
        break;

      case 'chat_ack':
        final toId = (msg['to'] ?? '').toString();
        final id = (msg['id'] ?? '').toString();
        final delivered = msg['delivered'] == true;
        final list = _chats[toId];
        if (list != null) {
          final idx = list.indexWhere((m) => m.id == id);
          if (idx != -1) {
            list[idx] = list[idx].copyWith(delivered: delivered);
            notifyListeners();
          }
        }
        break;

      case 'call_invite':
        final fromId = (msg['from'] ?? '').toString();
        final fromName = (msg['fromName'] ?? 'مستخدم').toString();
        final fromColor = (msg['fromColor'] ?? '#0F766E').toString();
        final callId = (msg['callId'] ?? '').toString();
        final isVideo = msg['isVideo'] == true;

        if (activeCall != null) {
          _signaling.rejectCall(to: fromId, callId: callId, reason: 'busy');
          return;
        }

        hasRemoteVideo = false;
        activeCall = CallSession(
          callId: callId,
          peerId: fromId,
          peerName: fromName,
          peerColor: fromColor,
          isVideo: isVideo,
          isIncoming: true,
          phase: CallPhase.incoming,
        );
        notifyListeners();
        break;

      case 'call_accept':
        final call = activeCall;
        if (call == null || call.callId != msg['callId']) return;
        activeCall = call.copyWith(phase: CallPhase.connecting);
        notifyListeners();

        final offer = await webrtc.createOffer(isVideo: call.isVideo);
        _signaling.sendOffer(
          to: call.peerId,
          callId: call.callId,
          sdp: {'sdp': offer.sdp, 'type': offer.type},
        );
        break;

      case 'call_reject':
        final reason = (msg['reason'] ?? 'declined').toString();
        statusBanner = switch (reason) {
          'busy' => 'المستخدم مشغول بمكالمة أخرى',
          'offline' => 'المستخدم غير متصل حالياً',
          _ => 'تم رفض المكالمة',
        };
        await webrtc.closeCall();
        _resetCallState();
        break;

      case 'call_hangup':
        statusBanner = 'انتهت المكالمة';
        await webrtc.closeCall();
        _resetCallState();
        break;

      case 'webrtc_offer':
        final call = activeCall;
        if (call == null || call.callId != msg['callId']) return;
        final sdp = msg['sdp'];
        if (sdp is Map<String, dynamic>) {
          final answer = await webrtc.handleOfferAndCreateAnswer(
            sdp,
            isVideo: call.isVideo,
          );
          _signaling.sendAnswer(
            to: call.peerId,
            callId: call.callId,
            sdp: {'sdp': answer.sdp, 'type': answer.type},
          );
        }
        break;

      case 'webrtc_answer':
        final call = activeCall;
        if (call == null || call.callId != msg['callId']) return;
        final sdp = msg['sdp'];
        if (sdp is Map<String, dynamic>) {
          await webrtc.setRemoteAnswer(sdp);
        }
        break;

      case 'webrtc_ice':
        final call = activeCall;
        if (call == null || call.callId != msg['callId']) return;
        final candidate = msg['candidate'];
        if (candidate is Map<String, dynamic>) {
          await webrtc.addIceCandidate(candidate);
        }
        break;

      case 'error':
        lastError = (msg['message'] ?? 'حدث خطأ غير متوقع').toString();
        notifyListeners();
        break;
    }
  }

  void _updateUsers(dynamic rawUsers) {
    if (rawUsers is! List) return;
    onlineUsers = rawUsers
        .whereType<Map<String, dynamic>>()
        .map(PeerUser.fromJson)
        .toList();
  }

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _callDurationTimer?.cancel();
    _msgSub?.cancel();
    _connSub?.cancel();
    _signaling.dispose();
    webrtc.dispose();
    super.dispose();
  }
}
