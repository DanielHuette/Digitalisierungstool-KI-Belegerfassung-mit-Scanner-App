
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../belegerfassung/client.dart';
import '../belegerfassung/verdict_sheet.dart';
import '../export/pdf_export.dart';
import '../scan/flatten.dart';
import '../storage/library.dart';
import '../ui/style.dart';
import 'edit_screen.dart';
import 'sheets.dart';

const _thumbnailSide = 520;
const _thumbnailQuality = 80;

Uint8List _thumbnail(ScannedPage page) => renderPageJpeg(page.source, page.corners, page.filter, _thumbnailSide, _thumbnailQuality);

Future<Uint8List> _pdf((List<ScannedPage>, QualityLevel) job) => buildPdf(job.$1, job.$2);

Future<Uint8List> renderThumbnail(ScannedPage page) => compute(_thumbnail, page);

const _invoiceLongSide = 2000;
const _invoiceJpegQuality = 82;

Uint8List _invoiceJpeg(ScannedPage page) => renderPageJpeg(page.source, page.corners, page.filter, _invoiceLongSide, _invoiceJpegQuality);

Future<Verdict> _sendToBelegerfassung(List<ScannedPage> pages, Uint8List pdf) async {
  final session = await belegerfassungSession();
  if (pages.length == 1) return sendInvoiceImage(await compute(_invoiceJpeg, pages.single), session);
  return sendStack(pdf, pages.length, session);
}

class DocumentScreen extends StatefulWidget {
  const DocumentScreen({super.key, required this.first, required this.addPage, required this.level, required this.library});

  final List<ScannedPage> first;
  final Future<List<ScannedPage>> Function(int nextNumber) addPage;
  final QualityLevel level;
  final PdfLibrary library;

  @override
  State<DocumentScreen> createState() => _DocumentScreenState();
}

class _DocumentScreenState extends State<DocumentScreen> {
  final _pages = <ScannedPage>[];
  final _thumbnails = <ScannedPage, Uint8List>{};
  final _name = TextEditingController(text: 'Scan');
  bool _building = false;
  String _progress = '';

  @override
  void initState() {
    super.initState();
    _append(widget.first);
  }

  Future<void> _append(List<ScannedPage> pages) async {
    setState(() => _pages.addAll(pages));
    for (final page in pages) {
      final thumb = await renderThumbnail(page);
      if (mounted) setState(() => _thumbnails[page] = thumb);
    }
  }

  Future<void> _edit(int index) async {
    final edited = await Navigator.of(context).push<ScannedPage>(
      MaterialPageRoute(builder: (_) => EditScreen(page: _pages[index], pageNumber: index + 1)),
    );
    if (edited == null || !mounted) return;
    setState(() {
      _thumbnails.remove(_pages[index]);
      _pages[index] = edited;
    });
    final thumb = await renderThumbnail(edited);
    if (mounted) setState(() => _thumbnails[edited] = thumb);
  }

  Future<void> _delete(int index) async {
    if (!await confirmDelete(context, 'Seite ${index + 1}')) return;
    setState(() => _thumbnails.remove(_pages.removeAt(index)));
    if (_pages.isEmpty && mounted) Navigator.of(context).pop();
  }

  void _moveForward(int index) => setState(() {
        final page = _pages.removeAt(index);
        _pages.insert(index - 1, page);
      });

  Future<void> _createPdf() async {
    setState(() {
      _building = true;
      _progress = '${_pages.length} ${_pages.length == 1 ? 'Seite wird' : 'Seiten werden'} aufbereitet …';
    });
    final pages = List.of(_pages), level = widget.level;
    final pdf = await compute(_pdf, (pages, level));
    final name = '${safeFileName(_name.text)}.pdf';
    final saved = await widget.library.add(name: name, pdf: pdf, preview: _thumbnails[_pages.first] ?? Uint8List(0), pages: _pages.length);
    if (!mounted) return;
    setState(() => _building = false);
    await showGlassSheet<void>(
      context,
      SendSheet(
        file: XFile(widget.library.pdfFile(saved).path, name: name, mimeType: 'application/pdf'),
        bytes: pdf.length,
        pages: _pages.length,
        level: level,
        sendToBelegerfassung: canSendToBelegerfassung ? () => _sendToBelegerfassung(pages, pdf) : null,
      ),
    );
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Palette.night,
      body: Stack(children: [
        SafeArea(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Row(children: [
                PlasticButton(
                  onTap: () => Navigator.of(context).pop(),
                  radius: 22,
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
                  child: const Text('Zurück', style: TextStyle(fontWeight: FontWeight.w600)),
                ),
                Expanded(child: Center(child: MetalText('DOKUMENT', style: sectionTitle()))),
                const SizedBox(width: 80),
              ]),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _name,
                style: const TextStyle(fontSize: 16),
                decoration: InputDecoration(
                  labelText: 'Name',
                  labelStyle: const TextStyle(color: Palette.muted),
                  filled: true,
                  fillColor: const Color(0x66050B1E),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.rim)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: const BorderSide(color: Palette.gold)),
                ),
              ),
            ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: 190,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 0.58,
                ),
                itemCount: _pages.length + 1,
                itemBuilder: (context, index) => index == _pages.length ? _addTile() : _pageTile(index),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
              child: PlasticButton(
                onTap: _building ? null : _createPdf,
                gold: true,
                radius: 28,
                padding: const EdgeInsets.symmetric(vertical: 17),
                child: const Center(child: Text('PDF erstellen', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16))),
              ),
            ),
          ]),
        ),
        if (_building)
          ColoredBox(
            color: const Color(0x9903060E),
            child: Center(
              child: Glass(
                padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 22),
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const CircularProgressIndicator(color: Palette.gold),
                  const SizedBox(height: 14),
                  Text(_progress),
                ]),
              ),
            ),
          ),
      ]),
    );
  }

  Widget _pageTile(int index) {
    final thumb = _thumbnails[_pages[index]];
    return Glass(
      padding: const EdgeInsets.all(8),
      radius: 16,
      child: Column(children: [
        Expanded(
          child: Stack(children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  boxShadow: const [BoxShadow(color: Palette.shadow, blurRadius: 12, offset: Offset(0, 6))],
                ),
                child: thumb == null
                    ? const Center(child: CircularProgressIndicator(color: Palette.gold))
                    : ClipRRect(borderRadius: BorderRadius.circular(8), child: Image.memory(thumb, fit: BoxFit.contain)),
              ),
            ),
            Positioned(
              left: 6,
              top: 6,
              child: Container(
                width: 26,
                height: 26,
                alignment: Alignment.center,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: goldButtonGradient),
                child: Text('${index + 1}', style: const TextStyle(color: Color(0xFF1D1408), fontWeight: FontWeight.w800, fontSize: 12)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        Row(children: [
          _small(Icons.chevron_left, 'Seite ${index + 1} nach vorn', index == 0 ? null : () => _moveForward(index)),
          const SizedBox(width: 6),
          _small(Icons.edit_outlined, 'Seite ${index + 1} bearbeiten', () => _edit(index)),
          const SizedBox(width: 6),
          _small(Icons.delete_outline, 'Seite ${index + 1} löschen', () => _delete(index)),
        ]),
      ]),
    );
  }

  Widget _small(IconData icon, String label, VoidCallback? onTap) => Expanded(
        child: PlasticButton(
          onTap: onTap,
          semanticLabel: label,
          radius: 12,
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Center(child: Icon(icon, size: 18)),
        ),
      );

  Widget _addTile() => GestureDetector(
        onTap: () async => _append(await widget.addPage(_pages.length + 1)),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            color: const Color(0x0FD6AE6C),
            border: Border.all(color: const Color(0x73E6BE7A), width: 1.5),
          ),
          child: const Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.add, color: Palette.goldLight, size: 30),
            SizedBox(height: 8),
            Text('Seite hinzufügen', style: TextStyle(color: Palette.goldLight, fontWeight: FontWeight.w600)),
          ]),
        ),
      );
}
