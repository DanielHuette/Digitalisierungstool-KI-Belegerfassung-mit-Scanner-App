import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'screens/home_screen.dart';
import 'ui/style.dart';
import 'ui/water_scene.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Palette.night,
  ));
  runApp(const ScanApp());
}

class ScanApp extends StatelessWidget {
  const ScanApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'RepoCity Scan',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: const _Shell(),
    );
  }
}

class _Shell extends StatefulWidget {
  const _Shell();

  @override
  State<_Shell> createState() => _ShellState();
}

const _appSlide = Duration(milliseconds: 700);
const _startHint = Duration(milliseconds: 2600);

class _ShellState extends State<_Shell> {
  final _drops = ValueNotifier<Offset?>(null);
  bool _started = false;
  bool _hint = false;

  @override
  void initState() {
    super.initState();
    Future.delayed(_startHint, () {
      if (mounted && !_started) setState(() => _hint = true);
    });
  }

  void _start() {
    if (!_started) setState(() => _started = true);
  }

  @override
  void dispose() {
    _drops.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTapDown: (details) => _started ? _drops.value = details.localPosition : _start(),
        child: Stack(fit: StackFit.expand, children: [
          WaterScene(drops: _drops, calm: _started, onIntroDone: _start),
          IgnorePointer(
            ignoring: _started,
            child: AnimatedOpacity(
              opacity: _hint && !_started ? 1 : 0,
              duration: const Duration(seconds: 1),
              child: Align(
                alignment: const Alignment(0, 0.86),
                child: MetalText('TIPPEN ZUM STARTEN', style: sectionTitle().copyWith(letterSpacing: 5), depth: 1),
              ),
            ),
          ),
          IgnorePointer(
            ignoring: !_started,
            child: AnimatedSlide(
              offset: _started ? Offset.zero : const Offset(0, 0.03),
              duration: _appSlide,
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(opacity: _started ? 1 : 0, duration: _appSlide, child: const HomeScreen()),
            ),
          ),
        ]),
      ),
    );
  }
}
