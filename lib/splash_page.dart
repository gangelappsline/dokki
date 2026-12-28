import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'onboarding_page.dart';
import 'store.dart';

const _accent = Color(0xFF2FA36A);

/// Pantalla de carga: carga la biblioteca mientras muestra una animación.
class SplashPage extends StatefulWidget {
  final Widget Function(Store store) homeBuilder;
  const SplashPage({super.key, required this.homeBuilder});
  @override
  State<SplashPage> createState() => _SplashPageState();
}

class _SplashPageState extends State<SplashPage> with TickerProviderStateMixin {
  static const _steps = [
    'Preparando tu biblioteca…',
    'Cargando tus documentos…',
    'Casi listo…',
  ];
  late final AnimationController _intro = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 900))
    ..forward();
  late final AnimationController _dots = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1200))
    ..repeat();
  late final Animation<double> _logoScale =
      CurvedAnimation(parent: _intro, curve: Curves.easeOutBack);
  int _step = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _intro.dispose();
    _dots.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    setState(() {
      _error = null;
      _step = 0;
    });
    final store = Store();
    try {
      // Duración mínima para que la animación de carga se alcance a ver.
      final minimum = Future<void>.delayed(const Duration(milliseconds: 2400));
      await store.init();
      if (mounted) setState(() => _step = 1);
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (mounted) setState(() => _step = 2);
      await minimum;
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
      return;
    }
    if (!mounted) return;
    final next = store.onboarded
        ? widget.homeBuilder(store)
        : OnboardingPage(
            store: store, nextBuilder: (_) => widget.homeBuilder(store));
    Navigator.of(context).pushReplacement(PageRouteBuilder(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, __, ___) => next,
        transitionsBuilder: (_, animation, __, child) =>
            FadeTransition(opacity: animation, child: child)));
  }

  Widget _dot(int i) => AnimatedBuilder(
      animation: _dots,
      builder: (_, __) {
        final t = (_dots.value - i * 0.2) % 1.0;
        final wave = 0.5 + 0.5 * math.sin(t * 2 * math.pi);
        return Container(
            margin: const EdgeInsets.symmetric(horizontal: 5),
            width: 12,
            height: 12,
            decoration: BoxDecoration(
                color: _accent.withValues(alpha: 0.25 + 0.75 * wave),
                shape: BoxShape.circle));
      });

  @override
  Widget build(BuildContext context) => Scaffold(
      backgroundColor: const Color(0xFFF7F8F7),
      body: SafeArea(
          child: Center(
              child: _error == null ? _loadingView() : _errorView())));

  Widget _loadingView() => Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          FadeTransition(
            opacity: _intro,
            child: ScaleTransition(
              scale: _logoScale,
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(36),
                  child: Image.asset('assets/icon/app_icon_512.png',
                      width: 160, height: 160)),
            ),
          ),
          const SizedBox(height: 24),
          FadeTransition(
              opacity: _intro,
              child: const Text('Dokki',
                  style: TextStyle(fontSize: 34, fontWeight: FontWeight.bold))),
          const Text('Escáner privado de documentos',
              style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 48),
          Row(
              mainAxisSize: MainAxisSize.min,
              children: List.generate(3, _dot)),
          const SizedBox(height: 28),
          SizedBox(
              width: 220,
              child: ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: TweenAnimationBuilder<double>(
                      tween: Tween<double>(begin: 0.0, end: (_step + 1) / _steps.length),
                      duration: const Duration(milliseconds: 500),
                      builder: (_, value, __) => LinearProgressIndicator(
                          value: value,
                          minHeight: 6,
                          color: _accent,
                          backgroundColor: _accent.withValues(alpha: 0.15))))),
          const SizedBox(height: 16),
          AnimatedSwitcher(
              duration: const Duration(milliseconds: 300),
              child: Text(_steps[_step],
                  key: ValueKey(_step),
                  style: const TextStyle(color: Colors.black87))),
        ],
      );

  Widget _errorView() => Padding(
        padding: const EdgeInsets.all(32),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.error_outline, size: 64, color: Colors.redAccent),
          const SizedBox(height: 16),
          const Text('No se pudo abrir la biblioteca',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Text(_error ?? '', textAlign: TextAlign.center),
          const SizedBox(height: 24),
          FilledButton.icon(
              onPressed: _start,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar')),
        ]),
      );
}
