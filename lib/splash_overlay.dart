
import 'package:flutter/material.dart';

class SplashOverlay extends StatefulWidget {
  const SplashOverlay({
    super.key,
    required this.assetPath,
    this.fadeIn = const Duration(milliseconds: 500),
    this.fadeOut = const Duration(milliseconds: 1500),
    this.onFinished,
  });
  final String assetPath;
  final Duration fadeIn;
  final Duration fadeOut;
  final VoidCallback? onFinished;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay> with SingleTickerProviderStateMixin {
  late final AnimationController _ctl;
  late final Animation<double> _opacity;
  @override
  void initState() {
    super.initState();
    final total = widget.fadeIn + widget.fadeOut;
    _ctl = AnimationController(vsync: this, duration: total);
    _opacity = TweenSequence<double>([
      TweenSequenceItem(tween: Tween(begin: 0.0, end: 1.0).chain(CurveTween(curve: Curves.easeOutCubic)), weight: widget.fadeIn.inMilliseconds.toDouble()),
      TweenSequenceItem(tween: Tween(begin: 1.0, end: 0.0).chain(CurveTween(curve: Curves.easeInCubic)), weight: widget.fadeOut.inMilliseconds.toDouble()),
    ]).animate(_ctl);
    _ctl.addStatusListener((s) { if (s == AnimationStatus.completed) widget.onFinished?.call(); });
    _ctl.forward();
  }
  @override
  void dispose() { _ctl.dispose(); super.dispose(); }
  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      ignoring: true,
      child: Container(
        color: const Color(0xFF0A1A44),
        alignment: Alignment.center,
        child: LayoutBuilder(
          builder: (_, cons) {
            final size = (cons.biggest.shortestSide * 0.45).clamp(180.0, 400.0);
            return FadeTransition(
              opacity: _opacity,
              child: Image.asset(widget.assetPath, width: size, fit: BoxFit.contain),
            );
          },
        ),
      ),
    );
  }
}
