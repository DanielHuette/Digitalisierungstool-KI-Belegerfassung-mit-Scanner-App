import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../export/pdf_export.dart';
import '../scan/corners.dart';
import '../scan/raster.dart';
import '../storage/library.dart';
import '../ui/style.dart';
import 'document_screen.dart';
import 'edit_screen.dart';
import 'sheets.dart';

const _qualityKey = 'quality';

ScannedPage _preparePhoto(Uint8List bytes) {
  final raster = decodePhoto(bytes);
  return ScannedPage(source: raster, corners: detectPageCorners(raster));
}
const _photoQuality = 95;

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _picker = ImagePicker();
  final _recentKey = GlobalKey();
  PdfLibrary? _library;
  List<SavedPdf> _saved = [];
  QualityLevel _level = QualityLevel.email;
  String? _error;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final prefs = await SharedPreferences.getInstance();
    final stored = prefs.getString(_qualityKey);
    final library = await PdfLibrary.open();
    final saved = await library.list();
    if (!mounted) return;
    setState(() {
      _level = QualityLevel.values.firstWhere((l) => l.name == stored, orElse: () => QualityLevel.email);
      _library = library;
      _saved = saved;
    });
  }

  Future<void> _refresh() async {
    final saved = await _library!.list();
    if (mounted) setState(() => _saved = saved);
  }

  Future<List<ScannedPage>> _capture(ImageSource source, int firstNumber) async {
    final files = source == ImageSource.camera
        ? [?await _picker.pickImage(source: ImageSource.camera, imageQuality: _photoQuality)]
        : await _picker.pickMultiImage(imageQuality: _photoQuality);
    final pages = <ScannedPage>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      final ScannedPage prepared;
      try {
        prepared = await compute(_preparePhoto, bytes);
      } on FormatException {
        setState(() => _error = 'Ein Bild konnte nicht gelesen werden.');
        continue;
      }
      if (!mounted) break;
      final edited = await Navigator.of(context).push<ScannedPage>(
        MaterialPageRoute(builder: (_) => EditScreen(page: prepared, pageNumber: firstNumber + pages.length)),
      );
      if (edited != null) pages.add(edited);
    }
    return pages;
  }

  Future<void> _scan(ImageSource source) async {
    setState(() => _error = null);
    final pages = await _capture(source, 1);
    if (pages.isEmpty || !mounted) return;
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => DocumentScreen(
        first: pages,
        addPage: (next) => _capture(ImageSource.camera, next),
        level: _level,
        library: _library!,
      ),
    ));
    await _refresh();
  }

  Future<void> _chooseQuality() => showGlassSheet<void>(
        context,
        QualitySheet(
          current: _level,
          onChanged: (level) async {
            setState(() => _level = level);
            await (await SharedPreferences.getInstance()).setString(_qualityKey, level.name);
          },
        ),
      );

  Future<void> _deleteSaved(SavedPdf pdf) async {
    if (!await confirmDelete(context, '„${pdf.name}“')) return;
    await _library!.remove(pdf);
    await _refresh();
  }

  void _shareSaved(SavedPdf pdf) => SharePlus.instance.share(ShareParams(
        files: [XFile(_library!.pdfFile(pdf).path, name: pdf.name, mimeType: 'application/pdf')],
        title: pdf.name,
      ));

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.of(context).padding.bottom;
    return Stack(children: [
      CustomScrollView(slivers: [
        SliverSafeArea(
          bottom: false,
          sliver: SliverPadding(
            padding: EdgeInsets.fromLTRB(18, 10, 18, 150 + bottom),
            sliver: SliverList.list(children: [
              _header(),
              const SizedBox(height: 18),
              const Text('Scannen.', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1.02, letterSpacing: -0.8)),
              Row(children: [
                MetalText('Senden.', style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1.02, letterSpacing: -0.8), depth: 2),
                const Text(' Fertig.', style: TextStyle(fontSize: 40, fontWeight: FontWeight.w800, height: 1.02, letterSpacing: -0.8)),
              ]),
              const SizedBox(height: 8),
              const Text('Dokumente fotografieren, sauber zuschneiden und als PDF verschicken. Alles bleibt auf deinem Handy.',
                  style: TextStyle(color: Palette.muted, fontSize: 16)),
              const SizedBox(height: 22),
              _tiles(),
              const SizedBox(height: 28),
              MetalText('ZULETZT GESCANNT', key: _recentKey, style: sectionTitle(), depth: 1),
              const SizedBox(height: 14),
              if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 10), child: Text(_error!, style: const TextStyle(color: Palette.badText))),
              if (_saved.isEmpty)
                const Glass(
                  child: Text('Noch keine Dokumente. Tippe auf Scannen, um zu beginnen.',
                      textAlign: TextAlign.center, style: TextStyle(color: Palette.muted)),
                )
              else
                for (final pdf in _saved) Padding(padding: const EdgeInsets.only(bottom: 12), child: _savedRow(pdf)),
            ]),
          ),
        ),
      ]),
      Positioned(
        left: 0,
        right: 0,
        bottom: 0,
        child: Container(
          padding: EdgeInsets.fromLTRB(20, 24, 20, 18 + bottom),
          decoration: const BoxDecoration(
            gradient: LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00070C1C), Color(0xEB070C1C)], stops: [0, 0.45]),
          ),
          child: Center(
            child: PlasticButton(
              onTap: () => _scan(ImageSource.camera),
              gold: true,
              radius: 34,
              padding: const EdgeInsets.fromLTRB(14, 12, 32, 12),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: const BoxDecoration(shape: BoxShape.circle, color: Palette.navy),
                  child: const Icon(Icons.document_scanner_outlined, color: Palette.goldLight, size: 20),
                ),
                const SizedBox(width: 12),
                const Text('Scannen', style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              ]),
            ),
          ),
        ),
      ),
    ]);
  }

  Widget _header() => Row(children: [
        Image.asset('assets/bilder/emblem.png', width: 44, height: 44),
        const SizedBox(width: 12),
        Image.asset('assets/bilder/wortmarke.png', height: 30, semanticLabel: 'RepoCity'),
        const Spacer(),
        PlasticButton(
          onTap: () => showGlassSheet<void>(context, const PrivacySheet()),
          semanticLabel: 'Sicherheit und Datenschutz',
          radius: 23,
          padding: const EdgeInsets.all(11),
          child: const Icon(Icons.verified_user_outlined, size: 20),
        ),
      ]);

  Widget _tiles() {
    final tiles = [
      (icon: Icons.photo_camera_outlined, title: 'Kamera', text: 'Seite fotografieren', onTap: () => _scan(ImageSource.camera), main: true),
      (icon: Icons.photo_library_outlined, title: 'Aus Galerie', text: 'Fotos übernehmen', onTap: () => _scan(ImageSource.gallery), main: false),
      (
        icon: Icons.folder_outlined,
        title: 'Meine PDFs',
        text: _saved.isEmpty ? 'Auf diesem Gerät' : '${_saved.length} ${_saved.length == 1 ? 'Dokument' : 'Dokumente'}',
        onTap: () => Scrollable.ensureVisible(_recentKey.currentContext!, duration: const Duration(milliseconds: 500)),
        main: false,
      ),
      (icon: Icons.tune, title: 'Qualität', text: _level.label, onTap: _chooseQuality, main: false),
    ];
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 14,
      crossAxisSpacing: 14,
      childAspectRatio: 1.05,
      children: [
        for (final tile in tiles)
          PlasticButton(
            onTap: tile.onTap,
            radius: 24,
            padding: const EdgeInsets.fromLTRB(16, 18, 14, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    gradient: tile.main
                        ? goldButtonGradient
                        : const RadialGradient(center: Alignment(-0.4, -0.5), colors: [Color(0x59F0CF87), Color(0x14D6AE6C)]),
                    border: Border.all(color: const Color(0x59E6BE7A)),
                    boxShadow: const [BoxShadow(color: Palette.shadow, blurRadius: 12, offset: Offset(0, 6), spreadRadius: -4)],
                  ),
                  child: Icon(tile.icon, size: 22, color: tile.main ? const Color(0xFF1D1408) : Palette.goldLight),
                ),
                const Spacer(),
                const Icon(Icons.chevron_right, size: 18, color: Palette.muted),
              ]),
              const Spacer(),
              Text(tile.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(tile.text, style: const TextStyle(fontSize: 13, color: Palette.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
      ],
    );
  }

  Widget _savedRow(SavedPdf pdf) {
    final preview = _library!.previewFile(pdf);
    final date = '${pdf.created.day.toString().padLeft(2, '0')}.${pdf.created.month.toString().padLeft(2, '0')}.${pdf.created.year}';
    return Glass(
      padding: const EdgeInsets.all(12),
      radius: 18,
      child: Row(children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: Container(
            width: 52,
            height: 68,
            color: Colors.white,
            child: preview.existsSync() ? Image.file(File(preview.path), fit: BoxFit.cover) : null,
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(pdf.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 3),
            Text('$date · ${pdf.pages} S. · ${megabytes(pdf.bytes)}', style: const TextStyle(fontSize: 13, color: Palette.muted)),
          ]),
        ),
        PlasticButton(onTap: () => _shareSaved(pdf), semanticLabel: 'Teilen', radius: 22, padding: const EdgeInsets.all(10), child: const Icon(Icons.ios_share, size: 18)),
        const SizedBox(width: 8),
        PlasticButton(onTap: () => _deleteSaved(pdf), semanticLabel: 'Löschen', radius: 22, padding: const EdgeInsets.all(10), child: const Icon(Icons.delete_outline, size: 18)),
      ]),
    );
  }
}
