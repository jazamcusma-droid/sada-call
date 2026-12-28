import 'package:flutter_webrtc/flutter_webrtc.dart';

class WebRtcService {
  final RTCVideoRenderer localRenderer = RTCVideoRenderer();
  final RTCVideoRenderer remoteRenderer = RTCVideoRenderer();

  RTCPeerConnection? _peerConnection;
  MediaStream? _localStream;
  MediaStream? _remoteStream;
  bool _renderersInitialized = false;
  bool _remoteDescriptionSet = false;
  final List<RTCIceCandidate> _pendingIceCandidates = [];

  bool isMicMuted = false;
  bool isCameraEnabled = true;
  bool isSpeakerOn = true;

  void Function(RTCIceCandidate candidate)? onIceCandidate;
  void Function(RTCPeerConnectionState state)? onConnectionState;
  void Function()? onRemoteStreamChanged;

  static const List<Map<String, dynamic>> defaultIceServers = [
    {'urls': 'stun:stun.l.google.com:19302'},
    {'urls': 'stun:stun1.l.google.com:19302'},
  ];

  List<Map<String, dynamic>> _iceServers = List<Map<String, dynamic>>.from(
    defaultIceServers,
  );

  List<Map<String, dynamic>> get iceServers => List.unmodifiable(_iceServers);

  void updateIceServers(dynamic rawServers) {
    if (rawServers is! List) return;
    final parsed = <Map<String, dynamic>>[];
    for (final entry in rawServers) {
      if (entry is Map) {
        final urls = entry['urls'];
        if (urls is String && urls.trim().isNotEmpty ||
            urls is List && urls.isNotEmpty) {
          parsed.add(Map<String, dynamic>.from(entry));
        }
      }
    }
    if (parsed.isNotEmpty) {
      _iceServers = parsed;
    }
  }

  Map<String, dynamic> get _iceConfig => {
        'iceServers': _iceServers,
        'sdpSemantics': 'unified-plan',
      };

  Future<void> ensureRenderers() async {
    if (_renderersInitialized) return;
    await localRenderer.initialize();
    await remoteRenderer.initialize();
    _renderersInitialized = true;
  }

  Future<void> initCall({required bool isVideo}) async {
    await ensureRenderers();
    await closeCall();

    isMicMuted = false;
    isCameraEnabled = isVideo;
    isSpeakerOn = isVideo;
    _remoteDescriptionSet = false;
    _pendingIceCandidates.clear();

    final mediaConstraints = <String, dynamic>{
      'audio': {
        'echoCancellation': true,
        'noiseSuppression': true,
        'autoGainControl': true,
      },
      'video': isVideo
          ? {
              'facingMode': 'user',
              'width': {'ideal': 640},
              'height': {'ideal': 480},
              'frameRate': {'ideal': 24},
            }
          : false,
    };

    _localStream = await navigator.mediaDevices.getUserMedia(mediaConstraints);
    localRenderer.srcObject = _localStream;

    final pc = await createPeerConnection(_iceConfig);
    _peerConnection = pc;

    for (final track in _localStream!.getTracks()) {
      await pc.addTrack(track, _localStream!);
    }

    pc.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate != null && candidate.candidate!.isNotEmpty) {
        onIceCandidate?.call(candidate);
      }
    };

    pc.onTrack = (RTCTrackEvent event) {
      if (event.streams.isNotEmpty) {
        _remoteStream = event.streams.first;
        remoteRenderer.srcObject = _remoteStream;
        onRemoteStreamChanged?.call();
      }
    };

    pc.onConnectionState = (RTCPeerConnectionState state) {
      onConnectionState?.call(state);
    };

    try {
      await Helper.setSpeakerphoneOn(isSpeakerOn);
    } catch (_) {
      // Ignore on unsupported platforms
    }
  }

  Future<RTCSessionDescription> createOffer({required bool isVideo}) async {
    final pc = _peerConnection;
    if (pc == null) {
      throw StateError('PeerConnection not initialized');
    }
    final offer = await pc.createOffer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': isVideo,
    });
    await pc.setLocalDescription(offer);
    return offer;
  }

  Future<RTCSessionDescription> handleOfferAndCreateAnswer(
    Map<String, dynamic> sdpMap, {
    required bool isVideo,
  }) async {
    final pc = _peerConnection;
    if (pc == null) {
      throw StateError('PeerConnection not initialized');
    }
    final remoteDesc = RTCSessionDescription(
      sdpMap['sdp'] as String?,
      sdpMap['type'] as String?,
    );
    await pc.setRemoteDescription(remoteDesc);
    _remoteDescriptionSet = true;
    await _flushPendingCandidates();

    final answer = await pc.createAnswer({
      'offerToReceiveAudio': true,
      'offerToReceiveVideo': isVideo,
    });
    await pc.setLocalDescription(answer);
    return answer;
  }

  Future<void> setRemoteAnswer(Map<String, dynamic> sdpMap) async {
    final pc = _peerConnection;
    if (pc == null) return;
    final remoteDesc = RTCSessionDescription(
      sdpMap['sdp'] as String?,
      sdpMap['type'] as String?,
    );
    await pc.setRemoteDescription(remoteDesc);
    _remoteDescriptionSet = true;
    await _flushPendingCandidates();
  }

  Future<void> addIceCandidate(Map<String, dynamic> candidateMap) async {
    final candidate = RTCIceCandidate(
      candidateMap['candidate'] as String?,
      candidateMap['sdpMid'] as String?,
      candidateMap['sdpMLineIndex'] is int
          ? candidateMap['sdpMLineIndex'] as int
          : int.tryParse('${candidateMap['sdpMLineIndex']}'),
    );

    if (_peerConnection == null || !_remoteDescriptionSet) {
      _pendingIceCandidates.add(candidate);
      return;
    }

    try {
      await _peerConnection!.addCandidate(candidate);
    } catch (_) {
      // Ignore stale ICE candidates
    }
  }

  Future<void> _flushPendingCandidates() async {
    final pc = _peerConnection;
    if (pc == null) return;
    final queued = List<RTCIceCandidate>.from(_pendingIceCandidates);
    _pendingIceCandidates.clear();
    for (final candidate in queued) {
      try {
        await pc.addCandidate(candidate);
      } catch (_) {}
    }
  }

  void toggleMute() {
    isMicMuted = !isMicMuted;
    final tracks = _localStream?.getAudioTracks() ?? [];
    for (final track in tracks) {
      track.enabled = !isMicMuted;
    }
  }

  void toggleCamera() {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    isCameraEnabled = !isCameraEnabled;
    for (final track in tracks) {
      track.enabled = isCameraEnabled;
    }
  }

  Future<void> switchCamera() async {
    final tracks = _localStream?.getVideoTracks() ?? [];
    if (tracks.isEmpty) return;
    try {
      await Helper.switchCamera(tracks.first);
    } catch (_) {}
  }

  Future<void> toggleSpeaker() async {
    isSpeakerOn = !isSpeakerOn;
    try {
      await Helper.setSpeakerphoneOn(isSpeakerOn);
    } catch (_) {}
  }

  Future<void> closeCall() async {
    _remoteDescriptionSet = false;
    _pendingIceCandidates.clear();

    try {
      _localStream?.getTracks().forEach((t) => t.stop());
      await _localStream?.dispose();
    } catch (_) {}
    _localStream = null;

    try {
      await _remoteStream?.dispose();
    } catch (_) {}
    _remoteStream = null;

    try {
      await _peerConnection?.close();
    } catch (_) {}
    _peerConnection = null;

    if (_renderersInitialized) {
      localRenderer.srcObject = null;
      remoteRenderer.srcObject = null;
    }
  }

  Future<void> dispose() async {
    await closeCall();
    if (_renderersInitialized) {
      await localRenderer.dispose();
      await remoteRenderer.dispose();
      _renderersInitialized = false;
    }
  }
}
