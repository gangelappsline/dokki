import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'store.dart';

const _accent = Color(0xFF2FA36A);

/// Carrusel de bienvenida: explica el uso de la app y pide los permisos.
/// Con [nextBuilder] se muestra en el primer inicio; sin él, es el tutorial
/// consultado desde Inicio y simplemente se cierra.
class OnboardingPage extends StatefulWidget {
  final Store store;
  final WidgetBuilder? nextBuilder;
  const OnboardingPage({super.key, required this.store, this.nextBuilder});
  @override
  State<OnboardingPage> createState() => _OnboardingPageState();
}

class _OnboardingPageState extends State<OnboardingPage> {
  final _controller = PageController();
  int _page = 0;
  PermissionStatus? _camera;

  bool get _review => widget.nextBuilder == null;

  @override
  void initState() {
    super.initState();
    Permission.camera.status.then((s) {
      if (mounted) setState(() => _camera = s);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _requestCamera() async {
    if (_camera?.isPermanentlyDenied == true) {
      await openAppSettings();
      return;
    }
    final status = await Permission.camera.request();
    if (mounted) setState(() => _camera = status);
  }

  Future<void> _finish() async {
    if (_review) {
      Navigator.pop(context);
      return;
    }
    await widget.store.markOnboarded();
    if (!mounted) return;
    Navigator.of(context)
        .pushReplacement(MaterialPageRoute(builder: widget.nextBuilder!));
  }

  Widget _slide({
    IconData? icon,
    Widget? visual,
    required String title,
    required String body,
    List<Widget> extra = const [],
  }) =>
      ListView(padding: const EdgeInsets.fromLTRB(28, 24, 28, 16), children: [
        Center(
            child: visual ??
                Container(
                    width: 120,
                    height: 120,
                    decoration: BoxDecoration(
                        color: _accent.withValues(alpha: 0.12),
                        shape: BoxShape.circle),
                    child: Icon(icon, size: 60, color: _accent))),
        const SizedBox(height: 32),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold)),
        const SizedBox(height: 14),
        Text(body,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 16, height: 1.4)),
        ...extra,
      ]);

  Widget _permissions() {
    final granted = _camera?.isGranted == true;
    return _slide(
      icon: Icons.lock_outline,
      title: 'Permisos',
      body:
          'Dokki pide solo lo necesario. Tus documentos se guardan en el almacenamiento privado de la app.',
      extra: [
        const SizedBox(height: 24),
        Card(
            color: Colors.white,
            elevation: 0,
            child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(children: [
                        const Icon(Icons.photo_camera_outlined, color: _accent),
                        const SizedBox(width: 10),
                        const Expanded(
                            child: Text('Cámara · obligatorio',
                                style: TextStyle(
                                    fontWeight: FontWeight.bold, fontSize: 16))),
                        if (granted)
                          const Icon(Icons.check_circle, color: _accent),
                      ]),
                      const SizedBox(height: 6),
                      const Text(
                          'Necesario para capturar las páginas de tus documentos.'),
                      if (!granted) ...[
                        const SizedBox(height: 12),
                        FilledButton.tonal(
                            onPressed: _requestCamera,
                            child: Text(_camera?.isPermanentlyDenied == true
                                ? 'Abrir ajustes'
                                : 'Permitir cámara')),
                      ],
                    ]))),
        const SizedBox(height: 12),
        const Card(
            color: Colors.white,
            elevation: 0,
            child: ListTile(
                leading: Icon(Icons.folder_outlined),
                title: Text('Almacenamiento · no requerido'),
                subtitle: Text(
                    'Dokki usa su espacio privado y el diálogo de compartir de Android.'))),
        const SizedBox(height: 12),
        const Card(
            color: Colors.white,
            elevation: 0,
            child: ListTile(
                leading: Icon(Icons.extension_outlined),
                title: Text('Servicios de Google Play'),
                subtitle: Text(
                    'El escáner puede descargar componentes la primera vez, con conexión a internet.'))),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final slides = [
      _slide(
        visual: Image.asset('assets/images/dokki_logo.png',
            height: 200, semanticLabel: 'Logo de Dokki'),
        title: 'Bienvenido a Dokki',
        body:
            'Escanea documentos con la cámara y compártelos como PDF o Word. Sin cuentas, anuncios ni marcas de agua.',
      ),
      _slide(
        icon: Icons.create_new_folder_outlined,
        title: 'Una carpeta por documento',
        body:
            'Al pulsar Escanear documento se crea una carpeta nueva. Captura las páginas con la cámara; el escáner recorta y mejora cada hoja.',
      ),
      _slide(
        icon: Icons.loop,
        title: 'Varios documentos seguidos',
        body:
            'Al terminar cada escaneo, Dokki pregunta si quieres escanear un nuevo documento. Cuando digas que no, te pedirá un nombre y el formato: PDF o Word.',
      ),
      _slide(
        icon: Icons.tune,
        title: 'Ajusta y comparte',
        body:
            'En Escaneos puedes rotar, recortar y mejorar cada página. En Archivos encuentras tus PDF y Word para compartirlos o renombrarlos.',
      ),
      _permissions(),
    ];
    final last = _page == slides.length - 1;
    return Scaffold(
      appBar: AppBar(
          title: Text(_review ? 'Cómo usar Dokki' : ''),
          actions: [
            if (!_review && !last)
              TextButton(onPressed: _finish, child: const Text('Omitir')),
          ]),
      body: SafeArea(
        child: Column(children: [
          Expanded(
              child: PageView(
                  controller: _controller,
                  onPageChanged: (i) => setState(() => _page = i),
                  children: slides)),
          Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: List.generate(
                  slides.length,
                  (i) => AnimatedContainer(
                      duration: const Duration(milliseconds: 250),
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _page ? 22 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                          color: i == _page ? _accent : Colors.black26,
                          borderRadius: BorderRadius.circular(4))))),
          const SizedBox(height: 20),
          Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
              child: Row(children: [
                TextButton(
                    onPressed: _page == 0
                        ? null
                        : () => _controller.previousPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut),
                    child: const Text('Atrás')),
                const Spacer(),
                FilledButton(
                    onPressed: last
                        ? _finish
                        : () => _controller.nextPage(
                            duration: const Duration(milliseconds: 300),
                            curve: Curves.easeInOut),
                    child: Padding(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        child: Text(last
                            ? (_review ? 'Cerrar' : 'Empezar')
                            : 'Siguiente'))),
              ])),
        ]),
      ),
    );
  }
}
