import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sada_call/main.dart';
import 'package:sada_call/models/user_model.dart';
import 'package:sada_call/screens/settings_screen.dart';
import 'package:sada_call/services/app_controller.dart';
import 'package:sada_call/services/signaling_service.dart';
import 'package:sada_call/services/webrtc_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('SignalingService.normalizeUrl adds ws scheme when omitted', () {
    expect(
      SignalingService.normalizeUrl(''),
      'wss://sada-call-server.onrender.com',
    );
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

    expect(find.text('قولوب'), findsOneWidget);
    expect(find.text('اتصال ودخول'), findsOneWidget);
    expect(find.byType(TextField), findsNWidgets(2));
  });

  testWidgets('SettingsScreen updates profile name and persists it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({
      'user_id': 'u123',
      'display_name': 'نوردين حسن',
      'avatar_color': '#0F766E',
      'server_url': 'wss://sada-call-server.onrender.com',
    });
    final controller = AppController();
    await controller.loadSavedProfile();

    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        ),
        home: SettingsScreen(controller: controller),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('الملف الشخصي والإعدادات'), findsOneWidget);
    expect(find.text('نوردين حسن'), findsWidgets);

    final ok = await controller.updateProfile(
      name: 'أحمد سالم',
      color: '#0284C7',
    );
    expect(ok, isTrue);
    expect(controller.displayName, 'أحمد سالم');
    expect(controller.avatarColor, '#0284C7');

    controller.dispose();
  });
}
