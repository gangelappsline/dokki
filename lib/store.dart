import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// Carpeta creada cada vez que el usuario inicia un proceso de escaneo.
class Folder {
  String id, name;
  Folder(this.id, this.name);
  Map<String, dynamic> toJson() => {'id': id, 'name': name};
  factory Folder.fromJson(Map<String, dynamic> j) =>
      Folder(j['id'] as String, j['name'] as String);
}

class Scan {
  String id, name;
  List<String> pages; // Nombres relativos, nunca rutas externas ni content URIs.
  String folder; // Id de la carpeta; vacío en escaneos anteriores a las carpetas.
  Scan(this.id, this.name, this.pages, {this.folder = ''});
  Map<String, dynamic> toJson() =>
      {'id': id, 'name': name, 'pages': pages, 'folder': folder};
  factory Scan.fromJson(Map<String, dynamic> j) => Scan(
      j['id'] as String, j['name'] as String,
      List<String>.from(j['pages'] as List),
      folder: (j['folder'] as String?) ?? '');
}

class Output {
  String name, file;
  Output(this.name, this.file);
  Map<String, dynamic> toJson() => {'name': name, 'file': file};
  factory Output.fromJson(Map<String, dynamic> j) =>
      Output(j['name'] as String, j['file'] as String);
}

class Store {
  static const _onboardingFile = 'onboarding.done';
  late Directory root;
  final folders = <Folder>[];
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
      if (data['folders'] != null) {
        folders.addAll((data['folders'] as List).map(
            (e) => Folder.fromJson(Map<String, dynamic>.from(e as Map))));
      }
      scans.addAll((data['scans'] as List)
          .map((e) => Scan.fromJson(Map<String, dynamic>.from(e as Map))));
      outputs.addAll((data['outputs'] as List)
          .map((e) => Output.fromJson(Map<String, dynamic>.from(e as Map))));
    }
  }

  File file(String name) => File(p.join(root.path, name));

  /// true cuando el usuario ya terminó el tutorial de bienvenida.
  bool get onboarded => file(_onboardingFile).existsSync();
  Future<void> markOnboarded() =>
      file(_onboardingFile).writeAsString('1', flush: true);

  String folderName(String id) {
    for (final f in folders) {
      if (f.id == id) return f.name;
    }
    return 'Sin carpeta';
  }

  Future<void> save() async {
    final temp = file('index.tmp');
    await temp.writeAsString(
        jsonEncode({
          'folders': folders.map((e) => e.toJson()).toList(),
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
    // Si la carpeta se queda vacía, se elimina también.
    if (scan.folder.isNotEmpty &&
        !scans.any((s) => s.folder == scan.folder)) {
      folders.removeWhere((f) => f.id == scan.folder);
    }
    await save();
  }

  Future<void> deleteOutput(Output output) async {
    final f = file(output.file);
    if (await f.exists()) await f.delete();
    outputs.remove(output);
    await save();
  }
}
