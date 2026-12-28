import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/web_socket_channel.dart';

class SignalingService {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _subscription;
  Timer? _pingTimer;
  bool _manualClose = false;

  final _messageController = StreamController<Map<String, dynamic>>.broadcast();
  final _connectedController = StreamController<bool>.broadcast();

  Stream<Map<String, dynamic>> get messages => _messageController.stream;
  Stream<bool> get connectionChanges => _connectedController.stream;

  bool get isConnected => _channel != null;

  static const String defaultServerUrl = 'wss://sada-call-server.onrender.com';

  static String normalizeUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return defaultServerUrl;
    if (trimmed.startsWith('ws://') || trimmed.startsWith('wss://')) {
      return trimmed;
    }
    if (trimmed.startsWith('http://')) {
      return 'ws://${trimmed.substring(7)}';
    }
    if (trimmed.startsWith('https://')) {
      return 'wss://${trimmed.substring(8)}';
    }
    return 'ws://$trimmed';
  }

  Future<void> connect(String rawUrl) async {
    await disconnect();
    _manualClose = false;

    final normalized = normalizeUrl(rawUrl);
    final uri = Uri.parse(normalized);
    final channel = WebSocketChannel.connect(uri);

    try {
      await channel.ready.timeout(const Duration(seconds: 8));
    } catch (e) {
      try {
        await channel.sink.close();
      } catch (_) {}
      rethrow;
    }

    _channel = channel;
    _connectedController.add(true);

    _subscription = channel.stream.listen(
      (data) {
        if (data is! String) return;
        try {
          final decoded = jsonDecode(data);
          if (decoded is Map<String, dynamic>) {
            _messageController.add(decoded);
          }
        } catch (_) {
          // Ignore malformed payloads
        }
      },
      onError: (_) {
        _handleClose();
      },
      onDone: _handleClose,
      cancelOnError: false,
    );

    _pingTimer?.cancel();
    _pingTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      send({'type': 'ping'});
    });
  }

  void _handleClose() {
    _pingTimer?.cancel();
    _pingTimer = null;
    _subscription?.cancel();
    _subscription = null;
    _channel = null;
    if (!_manualClose) {
      _connectedController.add(false);
    }
  }

  void send(Map<String, dynamic> payload) {
    final channel = _channel;
    if (channel == null) return;
    try {
      channel.sink.add(jsonEncode(payload));
    } catch (_) {
      _handleClose();
    }
  }

  void register({
    required String userId,
    required String name,
    required String avatarColor,
  }) {
    send({
      'type': 'register',
      'userId': userId,
      'name': name,
      'avatarColor': avatarColor,
    });
  }

  void sendChat({
    required String id,
    required String to,
    required String text,
  }) {
    send({
      'type': 'chat',
      'id': id,
      'to': to,
      'text': text,
    });
  }

  void inviteCall({
    required String to,
    required String callId,
    required bool isVideo,
  }) {
    send({
      'type': 'call_invite',
      'to': to,
      'callId': callId,
      'isVideo': isVideo,
    });
  }

  void acceptCall({required String to, required String callId}) {
    send({'type': 'call_accept', 'to': to, 'callId': callId});
  }

  void rejectCall({
    required String to,
    required String callId,
    String reason = 'declined',
  }) {
    send({
      'type': 'call_reject',
      'to': to,
      'callId': callId,
      'reason': reason,
    });
  }

  void hangupCall({required String to, required String callId}) {
    send({'type': 'call_hangup', 'to': to, 'callId': callId});
  }

  void sendOffer({
    required String to,
    required String callId,
    required Map<String, dynamic> sdp,
  }) {
    send({
      'type': 'webrtc_offer',
      'to': to,
      'callId': callId,
      'sdp': sdp,
    });
  }

  void sendAnswer({
    required String to,
    required String callId,
    required Map<String, dynamic> sdp,
  }) {
    send({
      'type': 'webrtc_answer',
      'to': to,
      'callId': callId,
      'sdp': sdp,
    });
  }

  void sendIceCandidate({
    required String to,
    required String callId,
    required Map<String, dynamic> candidate,
  }) {
    send({
      'type': 'webrtc_ice',
      'to': to,
      'callId': callId,
      'candidate': candidate,
    });
  }

  Future<void> disconnect() async {
    _manualClose = true;
    _pingTimer?.cancel();
    _pingTimer = null;
    await _subscription?.cancel();
    _subscription = null;
    final channel = _channel;
    _channel = null;
    if (channel != null) {
      try {
        await channel.sink.close();
      } catch (_) {}
    }
    _connectedController.add(false);
  }

  Future<void> dispose() async {
    await disconnect();
    await _messageController.close();
    await _connectedController.close();
  }
}
