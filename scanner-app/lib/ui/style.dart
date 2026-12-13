import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

abstract final class Palette {
  static const night = Color(0xFF070C1C);
  static const navy = Color(0xFF0D2350);
  static const navyLight = Color(0xFF16326B);
  static const gold = Color(0xFFD6AE6C);
  static const goldLight = Color(0xFFF0CF87);
  static const goldDeep = Color(0xFFB08A55);
  static const ink = Color(0xFFF4EFE6);
  static const muted = Color(0xFFB9B3A8);
  static const rim = Color(0x38E6BE7A);
  static const shadow = Color(0xCC020613);
  static const goodBack = Color(0x2478C88C);
  static const goodText = Color(0xFFCDEED6);
  static const badBack = Color(0x1FE67864);
  static const badText = Color(0xFFF3C9BF);
}

const brandFont = 'Syncopate';
const bodyFont = 'Archivo';

const metalGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFF8EAD0), Color(0xFFECD3AC), Color(0xFFD2B58D), Color(0xFF8A6942)],
  stops: [0, 0.38, 0.7, 1],
);

const goldButtonGradient = LinearGradient(
  begin: Alignment.topCenter,
  end: Alignment.bottomCenter,
  colors: [Color(0xFFF3D48C), Color(0xFFDCB26C), Color(0xFFA9824C)],
  stops: [0, 0.38, 1],
);

const glassGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [Color(0xE02A4686), Color(0xE0122658)],
);

class MetalText extends StatelessWidget {
  const MetalText(this.text, {super.key, required this.style, this.depth = 1.5});

  final String text;
  final TextStyle style;
  final double depth;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Transform.translate(
        offset: Offset(0, depth),
        child: Text(text, style: style.copyWith(color: const Color(0xCC2A1A06))),
      ),
      ShaderMask(
        blendMode: BlendMode.srcIn,
        shaderCallback: metalGradient.createShader,
        child: Text(text, style: style.copyWith(color: Palette.gold)),
      ),
    ]);
  }
}

class PlasticButton extends StatefulWidget {
  const PlasticButton({
    super.key,
    required this.onTap,
    required this.child,
    this.gold = false,
    this.radius = 22,
    this.padding = const EdgeInsets.all(16),
    this.semanticLabel,
    this.selected = false,
  });

  final VoidCallback? onTap;
  final Widget child;
  final bool gold;
  final double radius;
  final EdgeInsets padding;
  final String? semanticLabel;
  final bool selected;

  @override
  State<PlasticButton> createState() => _PlasticButtonState();
}

const _edgeDepth = 5.0;
const _pressDuration = Duration(milliseconds: 110);

class _PlasticButtonState extends State<PlasticButton> {
  bool _down = false;

  void _setDown(bool value) {
    if (value) HapticFeedback.lightImpact();
    setState(() => _down = value);
  }

  @override
  Widget build(BuildContext context) {
    final edge = widget.gold ? const Color(0xFF7A5A2C) : const Color(0xFF060E26);
    final face = widget.gold || widget.selected ? goldButtonGradient : glassGradient;
    final border = widget.gold || widget.selected ? const Color(0xB3FFF0D2) : Palette.rim;
    final lift = _down ? 1.0 : _edgeDepth;
    return Semantics(
      button: true,
      label: widget.semanticLabel,
      selected: widget.selected,
      child: GestureDetector(
        onTapDown: widget.onTap == null ? null : (_) => _setDown(true),
        onTapCancel: () => _setDown(false),
        onTapUp: (_) => setState(() => _down = false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: _pressDuration,
          curve: Curves.easeOut,
          margin: EdgeInsets.only(top: _edgeDepth - lift),
          decoration: BoxDecoration(
            color: edge,
            borderRadius: BorderRadius.circular(widget.radius),
            boxShadow: [
              BoxShadow(color: Palette.shadow, blurRadius: _down ? 6 : 22, offset: Offset(0, _down ? 3 : 14), spreadRadius: -6),
              if (widget.gold) BoxShadow(color: const Color(0x55D6AA64), blurRadius: _down ? 8 : 26, offset: const Offset(0, 8), spreadRadius: -8),
            ],
          ),
          padding: EdgeInsets.only(bottom: lift),
          child: Container(
            padding: widget.padding,
            decoration: BoxDecoration(
              gradient: face,
              borderRadius: BorderRadius.circular(widget.radius),
              border: Border.all(color: border),
            ),
            foregroundDecoration: BoxDecoration(
              borderRadius: BorderRadius.circular(widget.radius),
              gradient: const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.center,
                colors: [Color(0x26FFFFFF), Color(0x00FFFFFF)],
              ),
            ),
            child: DefaultTextStyle.merge(
              style: TextStyle(color: widget.gold || widget.selected ? const Color(0xFF1D1408) : Palette.ink),
              child: IconTheme.merge(
                data: IconThemeData(color: widget.gold || widget.selected ? const Color(0xFF1D1408) : Palette.goldLight),
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class Glass extends StatelessWidget {
  const Glass({super.key, required this.child, this.radius = 20, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final double radius;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        gradient: glassGradient,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: Palette.rim),
        boxShadow: const [BoxShadow(color: Palette.shadow, blurRadius: 24, offset: Offset(0, 12), spreadRadius: -8)],
      ),
      child: child,
    );
  }
}

ThemeData buildTheme() {
  return ThemeData(
    brightness: Brightness.dark,
    fontFamily: bodyFont,
    scaffoldBackgroundColor: Palette.night,
    colorScheme: const ColorScheme.dark(primary: Palette.gold, surface: Palette.navy, onSurface: Palette.ink),
    textSelectionTheme: const TextSelectionThemeData(cursorColor: Palette.gold),
  );
}

TextStyle sectionTitle() => const TextStyle(fontFamily: brandFont, fontSize: 11, letterSpacing: 3.2, fontWeight: FontWeight.w700);
