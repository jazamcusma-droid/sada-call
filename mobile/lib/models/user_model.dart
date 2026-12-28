import 'package:material_ui/material_ui.dart';

enum ConnectionStatus { disconnected, connecting, connected, error }

enum CallPhase { idle, outgoing, incoming, connecting, active }

class PeerUser {
  const PeerUser({
    required this.userId,
    required this.name,
    required this.avatarColor,
    this.busy = false,
  });

  final String userId;
  final String name;
  final String avatarColor;
  final bool busy;

  factory PeerUser.fromJson(Map<String, dynamic> json) {
    return PeerUser(
      userId: (json['userId'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      avatarColor: (json['avatarColor'] ?? '#0F766E').toString(),
      busy: json['busy'] == true,
    );
  }

  Color get color => parseHexColor(avatarColor);

  String get initials {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return '؟';
    final parts = trimmed.split(RegExp(r'\s+'));
    if (parts.length >= 2) {
      return '${parts[0].characters.first}${parts[1].characters.first}';
    }
    return trimmed.characters.first;
  }
}

class ChatMessage {
  const ChatMessage({
    required this.id,
    required this.fromId,
    required this.toId,
    required this.text,
    required this.timestamp,
    required this.isMine,
    this.delivered = false,
  });

  final String id;
  final String fromId;
  final String toId;
  final String text;
  final DateTime timestamp;
  final bool isMine;
  final bool delivered;

  ChatMessage copyWith({bool? delivered}) {
    return ChatMessage(
      id: id,
      fromId: fromId,
      toId: toId,
      text: text,
      timestamp: timestamp,
      isMine: isMine,
      delivered: delivered ?? this.delivered,
    );
  }
}

class CallSession {
  const CallSession({
    required this.callId,
    required this.peerId,
    required this.peerName,
    required this.peerColor,
    required this.isVideo,
    required this.isIncoming,
    required this.phase,
    this.startedAt,
  });

  final String callId;
  final String peerId;
  final String peerName;
  final String peerColor;
  final bool isVideo;
  final bool isIncoming;
  final CallPhase phase;
  final DateTime? startedAt;

  Color get color => parseHexColor(peerColor);

  CallSession copyWith({
    CallPhase? phase,
    DateTime? startedAt,
    bool? isVideo,
  }) {
    return CallSession(
      callId: callId,
      peerId: peerId,
      peerName: peerName,
      peerColor: peerColor,
      isVideo: isVideo ?? this.isVideo,
      isIncoming: isIncoming,
      phase: phase ?? this.phase,
      startedAt: startedAt ?? this.startedAt,
    );
  }
}

Color parseHexColor(String hex) {
  final cleaned = hex.replaceAll('#', '').trim();
  if (cleaned.length == 6) {
    final value = int.tryParse('FF$cleaned', radix: 16);
    if (value != null) return Color(value);
  }
  return const Color(0xFF0F766E);
}

const List<String> kAvatarPalette = [
  '#0F766E',
  '#0284C7',
  '#7C3AED',
  '#DB2777',
  '#EA580C',
  '#059669',
  '#4F46E5',
  '#B45309',
];
