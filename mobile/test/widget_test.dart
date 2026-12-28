import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sada_call/main.dart';
import 'package:sada_call/models/user_model.dart';
import 'package:sada_call/services/signaling_service.dart';
import 'package:sada_call/services/webrtc_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('SignalingService.normalizeUrl adds ws scheme when omitted', () {
    expect(SignalingService.normalizeUrl(''), 'ws://10.0.2.2:8080');
    expect(
      SignalingService.normalizeUrl('192.168.1.5:8080'),
      'ws://192.168.1.5:8080',
    );
    expect(
      SignalingService.normalizeUrl('https://call.example.com'),
      'wss://call.example.com',
    );
    expect(
      SignalingService.normalizeUrl('wss://call.example.com'),
      'wss://call.example.com',
    );
  });

  test('PeerUser parses json and computes Arabic initials', () {
    final user = PeerUser.fromJson({
      'userId': 'u1',
      'name': 'أحمد علي',
      'avatarColor': '#0F766E',
      'busy': true,
    });
    expect(user.userId, 'u1');
    expect(user.busy, isTrue);
    expect(user.initials, 'أع');
  });

  test('WebRtcService.updateIceServers applies valid TURN/STUN entries', () {
    final webrtc = WebRtcService();
    expect(webrtc.iceServers.length, 2);

    webrtc.updateIceServers([
      {'urls': 'stun:stun.example.com:3478'},
      {
        'urls': ['turn:turn.example.com:3478'],
        'username': 'sada',
        'credential': 'pw',
      },
      {'urls': ''},
    ]);

    expect(webrtc.iceServers.length, 2);
    expect(webrtc.iceServers[0]['urls'], 'stun:stun.example.com:3478');
    expect(webrtc.iceServers[1]['username'], 'sada');
  });

  testWidgets('SadaCallApp renders Arabic RTL login screen', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const SadaCallApp());
    await tester.pumpAndSettle();

    expect(find.text('صدى للمكالمات'), findsOneWidget);
    expect(find.text('اتصال ودخول'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });
}
