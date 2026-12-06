import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'screens/home_screen.dart';
import 'state/hub_controller.dart';
import 'theme/cinema_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF09090F),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );
  runApp(const DaliHubApp());
}

class DaliHubApp extends StatefulWidget {
  const DaliHubApp({super.key, this.controller});
  final HubController? controller;

  @override
  State<DaliHubApp> createState() => _DaliHubAppState();
}

class _DaliHubAppState extends State<DaliHubApp> with WidgetsBindingObserver {
  late final HubController _controller;
  late final bool _ownsController;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? HubController();
    if (!_controller.initialized) {
      _controller.init();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _controller.handleLifecycleChanged(true);
    } else if (state == AppLifecycleState.resumed) {
      _controller.handleLifecycleChanged(false);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'DaliHub',
      debugShowCheckedModeBanner: false,
      theme: buildCinemaTheme(),
      home: HomeScreen(controller: _controller),
    );
  }
}
