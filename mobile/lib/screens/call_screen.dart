import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../models/user_model.dart';
import '../services/app_controller.dart';
import '../theme/app_theme.dart';

class CallScreen extends StatelessWidget {
  const CallScreen({
    super.key,
    required this.controller,
    required this.call,
  });

  final AppController controller;
  final CallSession call;

  String _formatDuration(Duration d) {
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    if (hours > 0) {
      return '$hours:$minutes:$seconds';
    }
    return '$minutes:$seconds';
  }

  String _statusText() {
    return switch (call.phase) {
      CallPhase.incoming =>
        call.isVideo ? 'مكالمة فيديو واردة...' : 'مكالمة صوتية واردة...',
      CallPhase.outgoing => 'جاري الرنين...',
      CallPhase.connecting => 'جاري تأسيس الاتصال...',
      CallPhase.active => _formatDuration(controller.callDuration),
      CallPhase.idle => '',
    };
  }

  @override
  Widget build(BuildContext context) {
    final showVideoStage =
        call.isVideo &&
        (call.phase == CallPhase.active || call.phase == CallPhase.connecting);

    return Scaffold(
      backgroundColor: AppTheme.callBgBottom,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (showVideoStage && controller.hasRemoteVideo)
            RTCVideoView(
              controller.webrtc.remoteRenderer,
              objectFit: RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
            )
          else
            Container(
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  colors: [AppTheme.callBgTop, AppTheme.callBgBottom],
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                ),
              ),
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.16),
                          width: 2,
                        ),
                      ),
                      child: CircleAvatar(
                        radius: 56,
                        backgroundColor: call.color,
                        child: Text(
                          call.peerName.trim().isEmpty
                              ? '؟'
                              : call.peerName.trim().characters.first,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 42,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      call.peerName,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _statusText(),
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.78),
                        fontSize: 16,
                      ),
                    ),
                  ],
                ),
              ),
            ),

          if (showVideoStage && controller.hasRemoteVideo)
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: SafeArea(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 14,
                  ),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.55),
                        Colors.transparent,
                      ],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                  ),
                  child: Column(
                    children: [
                      Text(
                        call.peerName,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _statusText(),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.85),
                          fontSize: 14,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          if (showVideoStage)
            Positioned(
              top: 96,
              left: 16,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: 112,
                  height: 156,
                  decoration: BoxDecoration(
                    color: Colors.black,
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.25),
                    ),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: controller.webrtc.isCameraEnabled
                      ? RTCVideoView(
                          controller.webrtc.localRenderer,
                          mirror: true,
                          objectFit:
                              RTCVideoViewObjectFit.RTCVideoViewObjectFitCover,
                        )
                      : const Center(
                          child: Icon(
                            Icons.videocam_off_rounded,
                            color: Colors.white70,
                            size: 32,
                          ),
                        ),
                ),
              ),
            ),

          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
                child: call.phase == CallPhase.incoming
                    ? _IncomingControls(
                        onAccept: controller.acceptIncomingCall,
                        onReject: controller.rejectIncomingCall,
                      )
                    : _ActiveControls(controller: controller, call: call),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _IncomingControls extends StatelessWidget {
  const _IncomingControls({
    required this.onAccept,
    required this.onReject,
  });

  final VoidCallback onAccept;
  final VoidCallback onReject;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        _RoundCallButton(
          icon: Icons.call_end_rounded,
          label: 'رفض',
          background: AppTheme.danger,
          size: 68,
          onPressed: onReject,
        ),
        _RoundCallButton(
          icon: Icons.call_rounded,
          label: 'رد',
          background: AppTheme.online,
          size: 68,
          onPressed: onAccept,
        ),
      ],
    );
  }
}

class _ActiveControls extends StatelessWidget {
  const _ActiveControls({
    required this.controller,
    required this.call,
  });

  final AppController controller;
  final CallSession call;

  @override
  Widget build(BuildContext context) {
    final muted = controller.webrtc.isMicMuted;
    final camOn = controller.webrtc.isCameraEnabled;
    final speakerOn = controller.webrtc.isSpeakerOn;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.42),
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _RoundCallButton(
            icon: muted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: muted ? 'مكتوم' : 'كتم',
            background: muted
                ? Colors.white
                : Colors.white.withValues(alpha: 0.18),
            foreground: muted ? Colors.black87 : Colors.white,
            onPressed: controller.toggleMute,
          ),
          if (call.isVideo)
            _RoundCallButton(
              icon: camOn
                  ? Icons.videocam_rounded
                  : Icons.videocam_off_rounded,
              label: camOn ? 'الكاميرا' : 'مغلقة',
              background: camOn
                  ? Colors.white.withValues(alpha: 0.18)
                  : Colors.white,
              foreground: camOn ? Colors.white : Colors.black87,
              onPressed: controller.toggleCamera,
            ),
          if (call.isVideo)
            _RoundCallButton(
              icon: Icons.cameraswitch_rounded,
              label: 'تبديل',
              background: Colors.white.withValues(alpha: 0.18),
              onPressed: controller.switchCamera,
            ),
          _RoundCallButton(
            icon: speakerOn
                ? Icons.volume_up_rounded
                : Icons.volume_down_rounded,
            label: 'مكبر',
            background: speakerOn
                ? Colors.white
                : Colors.white.withValues(alpha: 0.18),
            foreground: speakerOn ? Colors.black87 : Colors.white,
            onPressed: controller.toggleSpeaker,
          ),
          _RoundCallButton(
            icon: Icons.call_end_rounded,
            label: 'إنهاء',
            background: AppTheme.danger,
            onPressed: () => controller.endCall(notifyPeer: true),
          ),
        ],
      ),
    );
  }
}

class _RoundCallButton extends StatelessWidget {
  const _RoundCallButton({
    required this.icon,
    required this.label,
    required this.background,
    required this.onPressed,
    this.foreground = Colors.white,
    this.size = 54,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final double size;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Material(
          color: background,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox(
              width: size,
              height: size,
              child: Icon(icon, color: foreground, size: size * 0.48),
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          label,
          style: TextStyle(
            color: Colors.white.withValues(alpha: 0.88),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}
