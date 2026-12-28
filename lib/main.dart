import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:docx_creator/docx_creator.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_doc_scanner/flutter_doc_scanner.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:permission_handler/permission_handler.dart';
import 'package:share_plus/share_plus.dart';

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
        home: const HomePage(),
      );
}

class Scan {
  String id, name;
  List<String>
      pages; // Nombres relativos, nunca rutas externas ni content URIs.
  Scan(this.id, this.name, this.pages);
  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'pages': pages};
  factory Scan.fromJson(Map<String, dynamic> j) => Scan(j['id'] as String,
      j['name'] as String, List<String>.from(j['pages'] as List));
}

class Output {
  String name, file;
  Output(this.name, this.file);
  Map<String, dynamic> toJson() => {'name': name, 'file': file};
  factory Output.fromJson(Map<String, dynamic> j) =>
      Output(j['name'] as String, j['file'] as String);
}

class Store {
  late Directory root;
  final scans = <Scan>[];
  final outputs = <Output>[];
  Future<void> init() async {
    root = Directory(
        p.join((await getApplicationDocumentsDirectory()).path, 'dokki'));
    await root.create(recursive: true);
    final index = File(p.join(root.path, 'index.json'));
    if (await index.exists()) {
      final data =
          jsonDecode(await index.readAsString()) as Map<String, dynamic>;
      scans.addAll((data['scans'] as List)
          .map((e) => Scan.fromJson(Map<String, dynamic>.from(e as Map))));
      outputs.addAll((data['outputs'] as List)
          .map((e) => Output.fromJson(Map<String, dynamic>.from(e as Map))));
    }
  }

  File file(String name) => File(p.join(root.path, name));
  Future<void> save() async {
    final temp = file('index.tmp');
    await temp.writeAsString(
        jsonEncode({
          'scans': scans.map((e) => e.toJson()).toList(),
          'outputs': outputs.map((e) => e.toJson()).toList()
        }),
        flush: true);
    final index = file('index.json');
    if (await index.exists()) await index.delete();
    await temp.rename(index.path);
  }

  Future<void> deleteScan(Scan scan) async {
    for (final page in scan.pages) {
      final f = file(page);
      if (await f.exists()) await f.delete();
    }
    scans.remove(scan);
    await save();
  }

  Future<void> deleteOutput(Output output) async {
    final f = file(output.file);
    if (await f.exists()) await f.delete();
    outputs.remove(output);
    await save();
  }
}

class HomePage extends StatefulWidget {
  const HomePage({super.key});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  final store = Store();
  bool loading = true;
  int tab = 0, limit = 5;
  final selected = <String>{};
  String format = 'pdf';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      await store.init();
    } catch (e) {
      _error('No se pudo abrir la biblioteca: $e');
    }
    if (mounted) setState(() => loading = false);
  }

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

  Future<void> _scan({bool pdfOnly = false}) async {
    // El plugin abre su propia actividad; el resultado puede ser null al cancelar.
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      _error('Se necesita permiso de cámara para escanear.');
      return;
    }
    await _busy(() async {
      if (pdfOnly) {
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
      } else {
        final result =
            await FlutterDocScanner().getScannedDocumentAsImages(page: limit);
        if (result == null || result.images.isEmpty) return;
        final id = DateTime.now().microsecondsSinceEpoch.toString();
        final pages = <String>[];
        try {
          for (var i = 0; i < result.images.length; i++) {
            final name = '${id}_$i.jpg';
            await store
                .file(name)
                .writeAsBytes(await _uriBytes(result.images[i]), flush: true);
            pages.add(name);
          }
          store.scans.add(Scan(id, 'Escaneo ${store.scans.length + 1}', pages));
          await store.save();
        } catch (_) {
          for (final name in pages) {
            await store.file(name).delete();
          }
          rethrow;
        }
        if (mounted) setState(() => tab = 1);
      }
    });
  }

  Future<void> _share(Output o) async {
    try {
      await Share.shareXFiles([XFile(store.file(o.file).path)], text: o.name);
    } catch (e) {
      _error('No se pudo compartir: $e');
    }
  }

  Future<String?> _name(String initial) async {
    final ctrl = TextEditingController(text: initial);
    final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
                title: const Text('Cambiar nombre'),
                content: TextField(
                    controller: ctrl,
                    autofocus: true,
                    maxLength: 70,
                    decoration: const InputDecoration(labelText: 'Nombre')),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(ctx),
                      child: const Text('Cancelar')),
                  FilledButton(
                      onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
                      child: const Text('Guardar'))
                ]));
    ctrl.dispose();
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
  Future<void> _generate() async {
    final chosen = store.scans.where((s) => selected.contains(s.id)).toList();
    if (chosen.isEmpty) {
      _error('Selecciona al menos un escaneo.');
      return;
    }
    await _busy(() async {
      final pages = chosen.expand((s) => s.pages).toList();
      final filename = '${DateTime.now().microsecondsSinceEpoch}.$format';
      final destination = store.file(filename);
      try {
        if (format == 'pdf') {
          final document = pw.Document(compress: true);
          for (final page in pages) {
            final bytes = await store.file(page).readAsBytes();
            final decoded = img.decodeImage(bytes);
            if (decoded == null)
              throw FormatException('Imagen inválida: $page');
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
        store.outputs.add(Output('Documento combinado', filename));
        await store.save();
        if (mounted)
          setState(() {
            selected.clear();
            tab = 3;
          });
      } catch (_) {
        if (await destination.exists()) await destination.delete();
        rethrow;
      }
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
        const Icon(Icons.document_scanner_outlined, size: 90, color: accent),
        const SizedBox(height: 24),
        const Text('Tus documentos,\nen tus manos.',
            style: TextStyle(fontSize: 32, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        const Text(
            'Escanea, ajusta y comparte documentos sin cuentas ni marcas de agua.'),
        const SizedBox(height: 36),
        FilledButton.icon(
            onPressed: () => _scan(),
            icon: const Icon(Icons.camera_alt_outlined),
            label: const Padding(
                padding: EdgeInsets.all(17),
                child: Text('Escanear documento'))),
        const SizedBox(height: 12),
        OutlinedButton.icon(
            onPressed: () => _scan(pdfOnly: true),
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
                subtitle: '${s.pages.length} página(s) · Toca para editar',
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
                onTap: () => _share(o),
                trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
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
