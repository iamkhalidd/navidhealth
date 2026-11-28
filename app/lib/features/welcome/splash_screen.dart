import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/tokens.dart';
import '../../widgets/common.dart';

/// First Flutter frame after the native splash: the mark on a forest glow,
/// with a ring that pulses unless reduce motion is on. Moves on after
/// [hold] (or on tap) to [next].
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.next,
    this.hold = const Duration(milliseconds: 1200),
  });

  final String next;
  final Duration hold;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final _ring = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(widget.hold, _go);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.of(context).disableAnimations) {
      _ring.stop();
    } else if (!_ring.isAnimating) {
      _ring.repeat();
    }
  }

  void _go() {
    if (mounted) context.go(widget.next);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ring.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: NavidColors.forest,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _go,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              center: Alignment(0, -0.16),
              radius: 1.1,
              colors: [
                Color(0xFF1F5238),
                NavidColors.forest,
                Color(0xFF08170F),
              ],
              stops: [0, 0.45, 1],
            ),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              _circle(500, border: 0.1),
              _circle(340, border: 0.18),
              Container(
                width: 320,
                height: 320,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [Color(0x38B5EA6B), Color(0x00B5EA6B)],
                    stops: [0, 0.68],
                  ),
                ),
              ),
              AnimatedBuilder(
                animation: _ring,
                builder: (context, _) {
                  final t = _ring.value;
                  return Opacity(
                    opacity: (0.5 * (1 - t)).clamp(0, 1),
                    child: Transform.scale(
                      scale: 0.7 + 0.55 * t,
                      child: _circle(220, border: 0.3),
                    ),
                  );
                },
              ),
              Semantics(
                label: 'Navid is loading',
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(30),
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x59B5EA6B),
                            blurRadius: 30,
                            offset: Offset(0, 18),
                          ),
                        ],
                      ),
                      child: const NavidMark(size: 104),
                    ),
                    const SizedBox(height: 22),
                    Text(
                      'Navid',
                      style: display(44, FontWeight.w600, color: Colors.white),
                    ),
                  ],
                ),
              ),
              Positioned(
                left: 24,
                right: 24,
                bottom: 52,
                child: Column(
                  children: [
                    Text(
                      'A doctor, wherever you are',
                      textAlign: TextAlign.center,
                      style: jakarta(
                        14,
                        FontWeight.w600,
                        color: const Color(0xFFD4EDAF),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _circle(double size, {required double border}) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: NavidColors.lime.withValues(alpha: border)),
      ),
    ),
  );
}
