import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'core/widgets/main_navigation.dart';
import 'features/auth/models/auth_state.dart';
import 'features/auth/pages/login_page.dart';
import 'features/auth/providers/auth_provider.dart';

class SplashPage extends ConsumerStatefulWidget {
  const SplashPage({super.key});

  @override
  ConsumerState<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends ConsumerState<SplashPage>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 4200),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AuthState>(authProvider, (previous, next) {
      if (next.status == AuthStatus.authenticated) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const MainNavigation()),
        );
      }

      if (next.status == AuthStatus.unauthenticated) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(builder: (_) => const LoginPage()),
        );
      }
    });

    return Scaffold(
      body: AnimatedBuilder(
        animation: _animation,
        builder: (context, child) => Stack(
          fit: StackFit.expand,
          children: [
            CustomPaint(painter: _RouteMapPainter(progress: _animation.value)),
            Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Transform.scale(
                    scale: 0.96 + (_animation.value * 0.04),
                    child: SvgPicture.asset(
                      'assets/branding/servicehub_icon_transparent.svg',
                      width: 190,
                      height: 190,
                      fit: BoxFit.contain,
                    ),
                  ),
                  const SizedBox(height: 18),
                  const Text(
                    'ServiceHub',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 30,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -.5,
                    ),
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    'Seu hub de serviços',
                    style: TextStyle(color: Color(0xFFB9EAF4), fontSize: 15),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RouteMapPainter extends CustomPainter {
  final double progress;
  const _RouteMapPainter({required this.progress});

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = const Color(0xFF061A3B);
    canvas.drawRect(Offset.zero & size, background);
    final route = Paint()
      ..color = const Color(0xFF17C8E3)
      ..strokeWidth = 3
      ..style = PaintingStyle.stroke;
    final secondary = Paint()
      ..color = const Color(0xFF19477A)
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;
    for (var i = 0; i < 9; i++) {
      final y = size.height * (0.08 + i * .12);
      canvas.drawLine(
        Offset(0, y),
        Offset(size.width, y + size.height * .12),
        secondary,
      );
    }
    for (var i = 0; i < 7; i++) {
      final x = size.width * (0.05 + i * .17);
      canvas.drawLine(
        Offset(x, 0),
        Offset(x + size.width * .18, size.height),
        secondary,
      );
    }
    final path = Path()
      ..moveTo(-20, size.height * .74)
      ..cubicTo(
        size.width * .22,
        size.height * .45,
        size.width * .32,
        size.height * .92,
        size.width * .55,
        size.height * .58,
      )
      ..cubicTo(
        size.width * .72,
        size.height * .32,
        size.width * .82,
        size.height * .55,
        size.width + 20,
        size.height * .22,
      );
    canvas.drawPath(path, route);
    final metric = path.computeMetrics().first;
    final tangent = metric.getTangentForOffset(metric.length * progress)!;
    final car = Paint()..color = const Color(0xFF38D8F0);
    canvas.drawCircle(tangent.position, 10, car);
    canvas.drawCircle(
      tangent.position,
      4,
      Paint()..color = const Color(0xFF061A3B),
    );
    for (final point in [
      Offset(size.width * .18, size.height * .44),
      Offset(size.width * .52, size.height * .58),
      Offset(size.width * .83, size.height * .25),
    ]) {
      canvas.drawCircle(point, 6, Paint()..color = Colors.white);
      canvas.drawCircle(point, 3, Paint()..color = const Color(0xFF159FC4));
    }
  }

  @override
  bool shouldRepaint(covariant _RouteMapPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
