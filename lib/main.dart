import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:docx_creator/docx_creator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:image/image.dart' as img;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:open_filex/open_filex.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

import 'onboarding_page.dart';
import 'splash_page.dart';
import 'store.dart';

const accent = Color(0xFF2FA36A);
void main() => runApp(const DokkiApp());

class DokkiApp extends StatelessWidget {
  const DokkiApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Dokki',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
            useMaterial3: true,
            colorScheme: ColorScheme.fromSeed(seedColor: accent),
            scaffoldBackgroundColor: const Color(0xFFF7F8F7),
            appBarTheme: const AppBarTheme(backgroundColor: Color(0xFFF7F8F7))),
        home: SplashPage(homeBuilder: (store) => HomePage(store: store)),
      );
}

class HomePage extends StatefulWidget {
  final Store store;
  const HomePage({super.key, required this.store});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  late final Store store = widget.store;
  bool loading = false;
  int tab = 0, limit = 5;
  final selected = <String>{};
  String format = 'pdf';
  void _error(String text) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _busy(Future<void> Function() action) async {
    setState(() => loading = true);
    try {
      await action();
    } catch (e) {
      _error('No se pudo completar la operación: $e');
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<Uint8List> _uriBytes(String uri) async {
    if (uri.startsWith('content:')) {
      final bytes = await const MethodChannel('dokki/uri')
          .invokeMethod<Uint8List>('readUri', {'uri': uri});
      if (bytes == null) throw StateError('El escáner no devolvió datos');
      return bytes;
    }
    return File(Uri.tryParse(uri)?.scheme == 'file'
            ? Uri.parse(uri).toFilePath()
            : uri)
        .readAsBytes();
  }

  /// Pide permiso de cámara; si está denegado ofrece abrir Ajustes.
  Future<bool> _cameraOk() async {
    final status = await Permission.camera.request();
    if (status.isGranted) return true;
    if (!mounted) return false;
    final open = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Permiso de cámara'),
                content: const Text(
                    'Dokki necesita la cámara para escanear. Puedes activarla en Ajustes.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, true),
                      child: const Text('Abrir ajustes'))
                ]));
    if (open == true) await openAppSettings();
    return false;
  }

  Future<void> _scanPdfDirect() async {
    if (!await _cameraOk()) return;
    await _busy(() async {
      final result =
          await FlutterDocScanner().getScannedDocumentAsPdf(page: limit);
      if (result == null) return;
      final filename = '${DateTime.now().microsecondsSinceEpoch}.pdf';
      await store
          .file(filename)
          .writeAsBytes(await _uriBytes(result.pdfUri), flush: true);
      store.outputs.add(Output('Escaneo PDF', filename));
      await store.save();
      if (mounted) setState(() => tab = 3);
    });
  }

  /// Flujo principal: crea una carpeta, escanea y pregunta si hay más
  /// documentos. Al terminar pide el nombre y el formato (PDF o Word).
  Future<void> _startDocumentFlow() async {
    if (!await _cameraOk()) return;
    final folder = Folder(DateTime.now().microsecondsSinceEpoch.toString(),
        'Carpeta ${store.folders.length + 1}');
    final scans = <Scan>[];
    while (true) {
      final scan = await _captureScan(folder, scans.length + 1);
      if (scan == null) break; // Cancelado por el usuario o sin páginas.
      scans.add(scan);
      if (!mounted) return;
      final more = await _askYesNo('¿Desea escanear un nuevo documento?',
          'Sí, escanear otro', 'No, terminar');
      if (!more) break;
    }
    if (scans.isEmpty) return;
    final saved =
        'Los escaneos quedaron guardados en "${folder.name}" dentro de Escaneos.';
    final name = await _name('Documento ${store.outputs.length + 1}',
        title: 'Nombre del documento', action: 'Siguiente');
    if (name == null) {
      _error(saved);
      return;
    }
    final fmt = await _askFormat();
    if (fmt == null) {
      _error(saved);
      return;
    }
    await _busy(() async {
      final pages = scans.expand((s) => s.pages).toList();
      final filename = await _render(pages, fmt);
      store.outputs.add(Output(name, filename));
      await store.save();
    });
    if (mounted) setState(() => tab = 3);
  }

  /// Captura un escaneo dentro de la carpeta. Devuelve null si se cancela.
  Future<Scan?> _captureScan(Folder folder, int number) async {
    final result =
        await FlutterDocScanner().getScannedDocumentAsImages(page: limit);
    if (!mounted || result == null || result.images.isEmpty) return null;
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final pages = <String>[];
    final scan = Scan(id, 'Documento $number', pages, folder: folder.id);
    setState(() => loading = true);
    try {
      for (var i = 0; i < result.images.length; i++) {
        final name = '${id}_$i.jpg';
        await store
            .file(name)
            .writeAsBytes(await _uriBytes(result.images[i]), flush: true);
        pages.add(name);
      }
      if (!store.folders.contains(folder)) store.folders.add(folder);
      store.scans.add(scan);
      await store.save();
      return scan;
    } catch (e) {
      store.scans.remove(scan);
      if (!store.scans.any((s) => s.folder == folder.id)) {
        store.folders.remove(folder);
      }
      for (final name in pages) {
        final f = store.file(name);
        if (await f.exists()) await f.delete();
      }
      _error('No se pudo completar la operación: $e');
      return null;
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<bool> _askYesNo(String question, String yes, String no) async =>
      await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
                  title: Text(question),
                  content:
                      const Text('Se guardará en la misma carpeta.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(no)),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(yes))
                  ])) ??
      false;

  Future<String?> _askFormat() => showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
              title: const Text('¿En qué formato lo guardamos?'),
              children: [
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, 'pdf'),
                    child: const ListTile(
                        leading: Icon(Icons.picture_as_pdf_outlined),
                        title: Text('PDF'))),
                SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, 'docx'),
                    child: const ListTile(
                        leading: Icon(Icons.description_outlined),
                        title: Text('Word (DOCX)'))),
              ]));

  /// Abre el archivo generado con la app del sistema que lo pueda mostrar.
  Future<void> _view(Output o) async {
    final isPdf = o.file.endsWith('.pdf');
    try {
      final result = await OpenFilex.open(
          store.file(o.file).path,
          type: isPdf
              ? 'application/pdf'
              : 'application/vnd.openxmlformats-officedocument.wordprocessingml.document');
      if (result.type != ResultType.done) {
        _error('No hay una app para abrir este archivo. ${result.message}');
      }
    } catch (e) {
      _error('No se pudo abrir el archivo: $e');
    }
  }

  /// Guarda una copia en el teléfono; el usuario elige la carpeta (Descargas, etc.).
  Future<void> _saveToPhone(Output o) async {
    final ext = o.file.endsWith('.pdf') ? 'pdf' : 'docx';
    try {
      final bytes = await store.file(o.file).readAsBytes();
      final path = await FilePicker.platform.saveFile(
          dialogTitle: 'Guardar documento',
          fileName: '${_safeName(o.name)}.$ext',
          bytes: bytes,
          type: FileType.custom,
          allowedExtensions: [ext]);
      if (path != null && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Documento guardado en el teléfono')));
      }
    } catch (e) {
      _error('No se pudo guardar el archivo: $e');
    }
  }

  String _safeName(String name) {
    final clean = name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return clean.isEmpty ? 'Documento' : clean;
  }

  Future<void> _share(Output o) async {
    try {
      await Share.shareXFiles([XFile(store.file(o.file).path)], text: o.name);
    } catch (e) {
      _error('No se pudo compartir: $e');
    }
  }

  Future<String?> _name(String initial,
      {String title = 'Cambiar nombre', String action = 'Guardar'}) async {
    final result = await showDialog<String>(
        context: context,
        builder: (_) => _NameDialog(
            initial: initial, title: title, action: action));
    return result?.isEmpty == true ? null : result;
  }

  Future<bool> _confirm() async =>
      await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
                  title: const Text('¿Eliminar archivo?'),
                  content: const Text('Esta acción no se puede deshacer.'),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: const Text('Cancelar')),
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('Eliminar'))
                  ])) ??
      false;
  /// Genera un PDF o DOCX a partir de las rutas de página y devuelve el nombre del archivo.
  Future<String> _render(List<String> pages, String fmt) async {
    final filename = '${DateTime.now().microsecondsSinceEpoch}.$fmt';
    final destination = store.file(filename);
    try {
      if (fmt == 'pdf') {
        final document = pw.Document(compress: true);
        for (final page in pages) {
          final bytes = await store.file(page).readAsBytes();
          final decoded = img.decodeImage(bytes);
          if (decoded == null) throw FormatException('Imagen inválida: $page');
          final portrait = decoded.height >= decoded.width;
          document.addPage(pw.Page(
              pageFormat:
                  portrait ? PdfPageFormat.a4 : PdfPageFormat.a4.landscape,
              margin: pw.EdgeInsets.zero,
              build: (_) => pw.Center(
                  child: pw.Image(pw.MemoryImage(bytes),
                      fit: pw.BoxFit.contain))));
        }
        await destination.writeAsBytes(await document.save(), flush: true);
      } else {
        final builder = docx();
        for (var i = 0; i < pages.length; i++) {
          if (i > 0) builder.pageBreak();
          final bytes = await store.file(pages[i]).readAsBytes();
          final decoded = img.decodeImage(bytes);
          if (decoded == null)
            throw FormatException('Imagen inválida: ${pages[i]}');
          // Dimensiones en puntos, ajustadas al área útil de una página A4.
          final scale = math.min(450 / decoded.width, 680 / decoded.height);
          builder.add(DocxImage(
              bytes: bytes,
              extension: 'jpg',
              width: decoded.width * scale,
              height: decoded.height * scale,
              align: DocxAlign.center));
        }
        await DocxExporter().exportToFile(builder.build(), destination.path);
      }
      return filename;
    } catch (_) {
      if (await destination.exists()) await destination.delete();
      rethrow;
    }
  }

  Future<void> _generate() async {
    final chosen = store.scans.where((s) => selected.contains(s.id)).toList();
    if (chosen.isEmpty) {
      _error('Selecciona al menos un escaneo.');
      return;
    }
    await _busy(() async {
      final pages = chosen.expand((s) => s.pages).toList();
      final filename = await _render(pages, format);
      store.outputs.add(Output('Documento combinado', filename));
      await store.save();
      if (mounted)
        setState(() {
          selected.clear();
          tab = 3;
        });
    });
  }

  Widget _tile(
          {required String title,
          String? subtitle,
          Widget? leading,
          Widget? trailing,
          VoidCallback? onTap}) =>
      Card(
          color: Colors.white,
          elevation: 0,
          child: ListTile(
              title: Text(title),
              subtitle: subtitle == null ? null : Text(subtitle),
              leading: leading,
              trailing: trailing,
              onTap: onTap));
  Widget _home() => ListView(padding: const EdgeInsets.all(24), children: [
        const SizedBox(height: 24),
        Center(
            child: Image.asset('assets/images/dokki_logo.png',
                height: 190, semanticLabel: 'Logo de Dokki')),
        const SizedBox(height: 24),
        const Text('Tus documentos,\nen tus manos.',
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        const Text(
            'Escanea, ajusta y comparte documentos sin cuentas ni marcas de agua.'),
        const SizedBox(height: 36),
        FilledButton.icon(
            onPressed: _startDocumentFlow,
            icon: const Icon(Icons.camera_alt_outlined),
            label: const Padding(
                padding: EdgeInsets.all(17),
                child: Text('Escanear documento'))),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: _scanPdfDirect,
            icon: const Icon(Icons.picture_as_pdf_outlined),
            label: const Text('Escanear PDF directamente')),
        const SizedBox(height: 20),
        Text('Máximo de páginas por escaneo: $limit'),
        Slider(
            value: limit.toDouble(),
            min: 1,
            max: 20,
            divisions: 19,
            label: '$limit',
            onChanged: (v) => setState(() => limit = v.round())),
        const SizedBox(height: 28),
        _tile(
            title: '${store.scans.length} escaneos guardados',
            leading: const Icon(Icons.collections_outlined),
            onTap: () => setState(() => tab = 1)),
        _tile(
            title: '${store.outputs.length} archivos generados',
            leading: const Icon(Icons.folder_outlined),
            onTap: () => setState(() => tab = 3)),
        _tile(
            title: 'Cómo usar Dokki y permisos',
            leading: const Icon(Icons.school_outlined),
            onTap: () => Navigator.push(context,
                MaterialPageRoute(builder: (_) => OnboardingPage(store: store)))),
      ]);
  Widget _scans() => store.scans.isEmpty
      ? const Center(child: Text('Aún no hay escaneos.'))
      : ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: store.scans.length,
          itemBuilder: (_, i) {
            final s = store.scans[i];
            return _tile(
                title: s.name,
                subtitle: '${s.pages.length} página(s) · ${store.folderName(s.folder)} · Toca para editar',
                leading: ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.file(store.file(s.pages.first),
                        width: 48,
                        height: 56,
                        fit: BoxFit.cover,
                        errorBuilder: (BuildContext context, Object exception,
                                StackTrace? stackTrace) =>
                            const Icon(Icons.broken_image))),
                onTap: () async {
                  await Navigator.push(
                      context,
                      MaterialPageRoute(
                          builder: (_) => EditPage(store: store, scan: s)));
                  if (mounted) setState(() {});
                },
                trailing: PopupMenuButton<String>(
                    onSelected: (value) async {
                      if (value == 'rename') {
                        final name = await _name(s.name);
                        if (name != null)
                          await _busy(() async {
                            s.name = name;
                            await store.save();
                          });
                      }
                      if (value == 'delete' && await _confirm())
                        await _busy(() async {
                          selected.remove(s.id);
                          await store.deleteScan(s);
                        });
                    },
                    itemBuilder: (_) => const [
                          PopupMenuItem(
                              value: 'rename', child: Text('Renombrar')),
                          PopupMenuItem(
                              value: 'delete', child: Text('Eliminar'))
                        ]));
          });
  Widget _create() => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Selecciona los escaneos',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        const Text('Las páginas se añadirán en el orden mostrado.'),
        for (final s in store.scans)
          CheckboxListTile(
              value: selected.contains(s.id),
              title: Text(s.name),
              subtitle: Text('${s.pages.length} página(s)'),
              secondary: Image.file(store.file(s.pages.first),
                  width: 40, height: 48, fit: BoxFit.cover),
              onChanged: (v) => setState(() {
                    if (v == true) {
                      selected.add(s.id);
                    } else {
                      selected.remove(s.id);
                    }
                  })),
        if (store.scans.isEmpty)
          const Padding(
              padding: EdgeInsets.all(24),
              child: Text('Escanea un documento primero.')),
        const Divider(),
        const Text('Formato de salida'),
        SegmentedButton<String>(segments: const [
          ButtonSegment(value: 'pdf', label: Text('PDF')),
          ButtonSegment(value: 'docx', label: Text('Word'))
        ], selected: {
          format
        }, onSelectionChanged: (v) => setState(() => format = v.first)),
        const SizedBox(height: 20),
        FilledButton.icon(
            onPressed: selected.isEmpty ? null : _generate,
            icon: const Icon(Icons.description_outlined),
            label: const Text('Generar documento')),
      ]);
  Widget _files() => store.outputs.isEmpty
      ? const Center(child: Text('Aún no hay archivos generados.'))
      : ListView.builder(
          padding: const EdgeInsets.all(12),
          itemCount: store.outputs.length,
          itemBuilder: (_, i) {
            final o = store.outputs[i];
            return _tile(
                title: o.name,
                subtitle: o.file.endsWith('.pdf') ? 'PDF' : 'Word · DOCX',
                leading: Icon(
                    o.file.endsWith('.pdf')
                        ? Icons.picture_as_pdf_outlined
                        : Icons.description_outlined,
                    color: accent),
                onTap: () => _view(o),
                trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      if (v == 'view') await _view(o);
                      if (v == 'save') await _saveToPhone(o);
                      if (v == 'share') await _share(o);
                      if (v == 'rename') {
                        final name = await _name(o.name);
                        if (name != null)
                          await _busy(() async {
                            o.name = name;
                            await store.save();
                          });
                      }
                      if (v == 'delete' && await _confirm())
                        await _busy(() => store.deleteOutput(o));
                    },
                    itemBuilder: (_) => const [
                          PopupMenuItem(value: 'view', child: Text('Ver')),
                          PopupMenuItem(
                              value: 'save',
                              child: Text('Guardar en el teléfono')),
                          PopupMenuItem(
                              value: 'share', child: Text('Compartir')),
                          PopupMenuItem(
                              value: 'rename', child: Text('Renombrar')),
                          PopupMenuItem(
                              value: 'delete', child: Text('Eliminar'))
                        ]));
          });
  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
            title: const Text('Dokki',
                style: TextStyle(fontWeight: FontWeight.bold)),
            actions: [
              if (loading)
                const Padding(
                    padding: EdgeInsets.all(14),
                    child: SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(strokeWidth: 2)))
            ]),
        body: loading
            ? const Center(child: CircularProgressIndicator())
            : IndexedStack(
                index: tab, children: [_home(), _scans(), _create(), _files()]),
        bottomNavigationBar: NavigationBar(
            selectedIndex: tab,
            onDestinationSelected: (i) => setState(() => tab = i),
            destinations: const [
              NavigationDestination(
                  icon: Icon(Icons.home_outlined), label: 'Inicio'),
              NavigationDestination(
                  icon: Icon(Icons.collections_outlined), label: 'Escaneos'),
              NavigationDestination(
                  icon: Icon(Icons.add_circle_outline), label: 'Crear'),
              NavigationDestination(
                  icon: Icon(Icons.folder_outlined), label: 'Archivos')
            ]),
      );
}

class EditPage extends StatefulWidget {
  final Store store;
  final Scan scan;
  const EditPage({super.key, required this.store, required this.scan});
  @override
  State<EditPage> createState() => _EditPageState();
}

class _EditPageState extends State<EditPage> {
  int index = 0, turns = 0;
  bool mono = false, saving = false;
  double brightness = 0, contrast = 1, crop = 0;
  void reset() => setState(() {
        turns = 0;
        mono = false;
        brightness = 0;
        contrast = 1;
        crop = 0;
      });
  Future<void> apply() async {
    setState(() => saving = true);
    try {
      final file = widget.store.file(widget.scan.pages[index]);
      var image = img.decodeImage(await file.readAsBytes());
      if (image == null) throw const FormatException('Imagen no reconocida');
      if (crop > 0) {
        final dx = (image.width * crop).round(),
            dy = (image.height * crop).round();
        image = img.copyCrop(image,
            x: dx,
            y: dy,
            width: image.width - dx * 2,
            height: image.height - dy * 2);
      }
      if (turns != 0) image = img.copyRotate(image, angle: turns * 90);
      if (mono) image = img.grayscale(image);
      if (brightness != 0)
        image = img.adjustColor(image, brightness: 1 + brightness * 0.8);
      if (contrast != 1)
        image = img.contrast(image, contrast: (contrast * 100).round());
      // Archivo temporal para no perder la imagen original si falla la escritura.
      final temp = File('${file.path}.tmp');
      await temp.writeAsBytes(img.encodeJpg(image, quality: 90), flush: true);
      await file.delete();
      await temp.rename(file.path);
      reset();
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Imagen guardada')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('No se pudo editar: $e')));
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final file = widget.store.file(widget.scan.pages[index]);
    return Scaffold(
        appBar: AppBar(title: Text(widget.scan.name)),
        body: saving
            ? const Center(child: CircularProgressIndicator())
            : ListView(padding: const EdgeInsets.all(16), children: [
                Text('Página ${index + 1} de ${widget.scan.pages.length}',
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                Container(
                    height: 360,
                    color: Colors.black12,
                    child: Center(
                        child: RotatedBox(
                            quarterTurns: turns,
                            child: Image.file(file,
                                key: ValueKey(
                                    '${file.path}-${file.lastModifiedSync()}'),
                                fit: BoxFit.contain)))),
                const SizedBox(height: 8),
                Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      IconButton(
                          onPressed: index == 0
                              ? null
                              : () {
                                  reset();
                                  setState(() => index--);
                                },
                          icon: const Icon(Icons.chevron_left)),
                      TextButton.icon(
                          onPressed: () =>
                              setState(() => turns = (turns + 1) % 4),
                          icon: const Icon(Icons.rotate_right),
                          label: const Text('Rotar 90°')),
                      IconButton(
                          onPressed: index == widget.scan.pages.length - 1
                              ? null
                              : () {
                                  reset();
                                  setState(() => index++);
                                },
                          icon: const Icon(Icons.chevron_right)),
                    ]),
                SwitchListTile(
                    title: const Text('Blanco y negro'),
                    value: mono,
                    onChanged: (v) => setState(() => mono = v)),
                Text('Recortar bordes: ${(crop * 100).round()}% por lado'),
                Slider(
                    value: crop,
                    min: 0,
                    max: 0.40,
                    onChanged: (v) => setState(() => crop = v)),
                Text('Brillo: ${(brightness * 100).round()}'),
                Slider(
                    value: brightness,
                    min: -1,
                    max: 1,
                    onChanged: (v) => setState(() => brightness = v)),
                Text('Contraste: ${(contrast * 100).round()}%'),
                Slider(
                    value: contrast,
                    min: 0.5,
                    max: 1.5,
                    onChanged: (v) => setState(() => contrast = v)),
                const SizedBox(height: 12),
                FilledButton.icon(
                    onPressed: apply,
                    icon: const Icon(Icons.save_outlined),
                    label: const Text('Aplicar a esta página')),
                const SizedBox(height: 8),
                const Text(
                    'El recorte elimina el mismo porcentaje de los cuatro lados. Los cambios se guardan al pulsar Aplicar.'),
              ]));
  }
}

/// Diálogo de nombre. Es dueño de su TextEditingController y lo libera en
/// dispose(), cuando el campo ya no está en el árbol; liberarlo tras
/// showDialog causaba "_dependents.isEmpty" al cerrar el diálogo.
class _NameDialog extends StatefulWidget {
  final String initial, title, action;
  const _NameDialog(
      {required this.initial, required this.title, required this.action});
  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _ctrl =
      TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
      title: Text(widget.title),
      content: TextField(
          controller: _ctrl,
          autofocus: true,
          maxLength: 70,
          decoration: const InputDecoration(labelText: 'Nombre')),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancelar')),
        FilledButton(
            onPressed: () => Navigator.pop(context, _ctrl.text.trim()),
            child: Text(widget.action))
      ]);
}
