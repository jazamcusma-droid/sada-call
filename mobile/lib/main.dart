import 'package:material_ui/material_ui.dart';

import 'screens/call_screen.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';
import 'services/app_controller.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const SadaCallApp());
}

class SadaCallApp extends StatefulWidget {
  const SadaCallApp({super.key});

  @override
  State<SadaCallApp> createState() => _SadaCallAppState();
}

class _SadaCallAppState extends State<SadaCallApp> {
  final AppController _controller = AppController();
  final GlobalKey<ScaffoldMessengerState> _messengerKey =
      GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    _controller.loadSavedProfile();
    _controller.addListener(_showBannerIfNeeded);
  }

  void _showBannerIfNeeded() {
    final msg = _controller.statusBanner;
    if (msg != null) {
      _controller.clearBanner();
      _messengerKey.currentState?.showSnackBar(
        SnackBar(
          content: Text(msg),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_showBannerIfNeeded);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'صدى للمكالمات',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _messengerKey,
      theme: AppTheme.light(),
      builder: (context, child) {
        return Directionality(
          textDirection: TextDirection.rtl,
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: ListenableBuilder(
        listenable: _controller,
        builder: (context, _) {
          if (!_controller.isInitialized) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }

          final activeCall = _controller.activeCall;
          if (activeCall != null) {
            return CallScreen(
              controller: _controller,
              call: activeCall,
            );
          }

          if (_controller.isLoggedIn) {
            return HomeScreen(controller: _controller);
          }

          return LoginScreen(controller: _controller);
        },
      ),
    );
  }
}
