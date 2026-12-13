import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

class SavedPdf {
  const SavedPdf({required this.id, required this.name, required this.pages, required this.created, required this.bytes});

  factory SavedPdf.fromJson(Map<String, dynamic> json) => SavedPdf(
        id: json['id'] as String,
        name: json['name'] as String,
        pages: json['pages'] as int,
        created: DateTime.parse(json['created'] as String),
        bytes: json['bytes'] as int,
      );

  final String id;
  final String name;
  final int pages;
  final DateTime created;
  final int bytes;

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'pages': pages, 'created': created.toIso8601String(), 'bytes': bytes};
}

class PdfLibrary {
  PdfLibrary(this.root);

  static Future<PdfLibrary> open() async {
    final base = await getApplicationDocumentsDirectory();
    final root = Directory('${base.path}/scans');
    await root.create(recursive: true);
    return PdfLibrary(root);
  }

  final Directory root;

  File get _index => File('${root.path}/index.json');
  File pdfFile(SavedPdf pdf) => File('${root.path}/${pdf.id}.pdf');
  File previewFile(SavedPdf pdf) => File('${root.path}/${pdf.id}.jpg');

  Future<List<SavedPdf>> list() async {
    if (!await _index.exists()) return [];
    final raw = jsonDecode(await _index.readAsString()) as List<dynamic>;
    return raw.map((e) => SavedPdf.fromJson(e as Map<String, dynamic>)).toList()
      ..sort((a, b) => b.created.compareTo(a.created));
  }

  Future<SavedPdf> add({required String name, required Uint8List pdf, required Uint8List preview, required int pages}) async {
    final created = DateTime.now();
    final entry = SavedPdf(id: created.microsecondsSinceEpoch.toString(), name: name, pages: pages, created: created, bytes: pdf.length);
    await pdfFile(entry).writeAsBytes(pdf, flush: true);
    await previewFile(entry).writeAsBytes(preview, flush: true);
    await _write([entry, ...await list()]);
    return entry;
  }

  Future<void> remove(SavedPdf entry) async {
    await _write((await list()).where((e) => e.id != entry.id).toList());
    for (final file in [pdfFile(entry), previewFile(entry)]) {
      if (await file.exists()) await file.delete();
    }
  }

  Future<void> _write(List<SavedPdf> entries) =>
      _index.writeAsString(jsonEncode(entries.map((e) => e.toJson()).toList()), flush: true);
}

String safeFileName(String raw) {
  final cleaned = raw.trim().replaceAll(RegExp(r'[\\/:*?"<>|]+'), '-');
  return cleaned.isEmpty ? 'Scan' : cleaned;
}
