import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _fallDelay = 0.4;
const _fallDuration = 1.15;
const _introHold = 1.9;
const _logoAspect = 2400 / 357;
const _shadowWidth = 2520 / 2400;
const _shadowHeight = 477 / 357;
const _calmFrameGap = Duration(milliseconds: 33);
const _waveActive = 9.0;
const _impactCentreY = 0.03;

class WaterScene extends StatefulWidget {
  const WaterScene({super.key, required this.drops, this.onImpact, this.onIntroDone, required this.calm});

  final ValueNotifier<Offset?> drops;
  final VoidCallback? onImpact;
  final VoidCallback? onIntroDone;
  final bool calm;

  @override
  State<WaterScene> createState() => _WaterSceneState();
}

class _WaterSceneState extends State<WaterScene> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  ui.FragmentShader? _shader;
  ui.Image? _logo;
  ui.Image? _shadow;
  double _time = 0;
  double _fallStart = double.infinity;
  double _impact = -100;
  double _calmSince = double.infinity;
  double _lastWave = 0;
  Duration _lastFrame = Duration.zero;
  Offset _drop = Offset.zero;
  double _dropTime = -100;
  bool _impactSent = false;
  bool _introSent = false;

  @override
  void initState() {
    super.initState();
    widget.drops.addListener(_onDrop);
    _load();
  }

  Future<void> _load() async {
    final program = await ui.FragmentProgram.fromAsset('shaders/water.frag');
    final logo = await _decode('assets/bilder/logo-gold.png');
    final shadow = await _decode('assets/bilder/schatten.png');
    if (!mounted) return;
    setState(() {
      _shader = program.fragmentShader();
      _logo = logo;
      _shadow = shadow;
      _fallStart = _time + _fallDelay;
    });
    if (MediaQuery.of(context).disableAnimations) {
      _impact = -100;
      _fallStart = -100;
      widget.onIntroDone?.call();
      return;
    }
    _ticker.start();
  }

  Future<ui.Image> _decode(String asset) async {
    final data = await rootBundle.load(asset);
    final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
    return (await codec.getNextFrame()).image;
  }

  void _onDrop() {
    final at = widget.drops.value;
    if (at == null) return;
    _drop = at;
    _dropTime = _time;
    _lastWave = _time;
  }

  @override
  void didUpdateWidget(WaterScene old) {
    super.didUpdateWidget(old);
    if (widget.calm && !old.calm) _calmSince = _time;
  }

  void _tick(Duration elapsed) {
    final quiet = widget.calm && _time - _calmSince > 1.4 && _time - _lastWave > _waveActive;
    if (quiet && elapsed - _lastFrame < _calmFrameGap) return;
    _lastFrame = elapsed;
    _time = elapsed.inMicroseconds / 1e6;
    final fall = (_time - _fallStart) / _fallDuration;
    if (fall >= 1 && !_impactSent) {
      _impactSent = true;
      _impact = _time;
      _lastWave = _time;
      HapticFeedback.heavyImpact();
      widget.onImpact?.call();
    }
    if (_impactSent && !_introSent && _time - _impact > _introHold) {
      _introSent = true;
      widget.onIntroDone?.call();
    }
    setState(() {});
  }

  @override
  void dispose() {
    widget.drops.removeListener(_onDrop);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final shader = _shader;
    if (shader == null) return const ColoredBox(color: Color(0xFF070C1C));
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _ScenePainter(
          shader: shader,
          logo: _logo!,
          shadow: _shadow!,
          time: _time,
          fall: ((_time - _fallStart) / _fallDuration).clamp(0.0, 1.0),
          impact: _impact,
          calm: widget.calm ? ((_time - _calmSince) / 0.9).clamp(0.0, 1.0) : 0,
          drop: _drop,
          dropTime: _dropTime,
          still: MediaQuery.of(context).disableAnimations,
        ),
      ),
    );
  }
}

class _ScenePainter extends CustomPainter {
  _ScenePainter({
    required this.shader,
    required this.logo,
    required this.shadow,
    required this.time,
    required this.fall,
    required this.impact,
    required this.calm,
    required this.drop,
    required this.dropTime,
    required this.still,
  });

  final ui.FragmentShader shader;
  final ui.Image logo;
  final ui.Image shadow;
  final double time;
  final double fall;
  final double impact;
  final double calm;
  final Offset drop;
  final double dropTime;
  final bool still;

  Offset _toScene(Offset p, Size size) {
    final aspect = size.width / size.height;
    return Offset((p.dx / size.width * 2 - 1) * aspect, 1 - p.dy / size.height * 2);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final eased = Curves.easeOut.transform(calm);
    final dropPoint = _toScene(drop, size);
    final values = [
      size.width, size.height, time, impact, 0.0, _impactCentreY, dropPoint.dx, dropPoint.dy, dropTime,
      eased, still ? 1.0 : math.min(1.0, time / 0.9), impact > 0 ? ((time - impact - 0.6) / 1.4).clamp(0.0, 1.0) : 0.0,
    ];
    for (var i = 0; i < values.length; i++) {
      shader.setFloat(i, values[i]);
    }
    canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
    _paintLogo(canvas, size, eased);
  }

  void _paintLogo(Canvas canvas, Size size, double eased) {
    final f = still ? 1.0 : math.pow(fall, 2.6).toDouble();
    final height = 1 - f;
    final opacity = (still ? 1.0 : (fall / 0.3).clamp(0.0, 1.0)) * (1 - eased);
    if (opacity <= 0) return;
    final aspect = size.width / size.height;
    var scale = math.min(0.3, 1.7 * aspect / _logoAspect) * (1 + 2.5 * height);
    if (fall >= 1 && impact > 0) {
      final after = time - impact;
      scale *= 1 - 0.035 * math.sin(after * 14) * math.exp(-after * 5);
    }
    scale *= 1 - eased * 0.3;
    final unit = size.height / 2;
    final centre = Offset(size.width / 2, size.height / 2 - (0.05 + height * 0.16 + eased * 0.25) * unit);
    final logoHeight = scale * unit;
    final logoRect = Rect.fromCenter(center: centre, width: logoHeight * _logoAspect, height: logoHeight);
    final shadowRect = Rect.fromCenter(
      center: centre + Offset((0.012 + height * 0.18) * unit, (0.03 + height * 0.22) * unit),
      width: logoRect.width * _shadowWidth * (1 + height * 0.5),
      height: logoRect.height * _shadowHeight * (1 + height * 0.5),
    );
    canvas.drawImageRect(
      shadow,
      Offset.zero & Size(shadow.width.toDouble(), shadow.height.toDouble()),
      shadowRect,
      Paint()
        ..colorFilter = ColorFilter.mode(const Color(0xFF020510).withValues(alpha: opacity * (0.25 + 0.65 * f)), BlendMode.srcIn)
        ..imageFilter = ui.ImageFilter.blur(sigmaX: 2 + height * 14, sigmaY: 2 + height * 14),
    );
    final blur = height * 9;
    canvas.save();
    canvas.translate(centre.dx, centre.dy);
    canvas.rotate(-height * 0.06);
    canvas.translate(-centre.dx, -centre.dy);
    canvas.drawImageRect(
      logo,
      Offset.zero & Size(logo.width.toDouble(), logo.height.toDouble()),
      logoRect,
      Paint()
        ..color = Colors.white.withValues(alpha: opacity)
        ..filterQuality = FilterQuality.medium
        ..imageFilter = blur > 0.2 ? ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur) : null,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScenePainter old) => true;
}
