import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

import '../belegerfassung/client.dart';
import '../belegerfassung/verdict_sheet.dart';
import '../export/pdf_export.dart';
import '../ui/style.dart';

String megabytes(int bytes) => '${(bytes / bytesPerMegabyte).toStringAsFixed(1).replaceAll('.', ',')} MB';

Future<T?> showGlassSheet<T>(BuildContext context, Widget child) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    barrierColor: const Color(0x8C03060E),
    builder: (context) => Container(
      padding: EdgeInsets.fromLTRB(18, 10, 18, 22 + MediaQuery.of(context).padding.bottom),
      decoration: const BoxDecoration(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xF51C346C), Color(0xFA091026)]),
        border: Border(top: BorderSide(color: Palette.rim)),
      ),
      child: SafeArea(
        top: false,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              width: 44,
              height: 5,
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(color: const Color(0x40FFFFFF), borderRadius: BorderRadius.circular(3)),
            ),
          ),
          child,
        ]),
      ),
    ),
  );
}

class QualitySheet extends StatefulWidget {
  const QualitySheet({super.key, required this.current, required this.onChanged});

  final QualityLevel current;
  final ValueChanged<QualityLevel> onChanged;

  @override
  State<QualitySheet> createState() => _QualitySheetState();
}

class _QualitySheetState extends State<QualitySheet> {
  late QualityLevel _level = widget.current;

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Qualität', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      const Text(
        'Gilt für jedes neue PDF. „E-Mail“ bleibt so klein, dass es bei GMX, WEB.DE, Gmail, Outlook und T-Online als Anhang durchgeht.',
        style: TextStyle(color: Palette.muted, fontSize: 14),
      ),
      const SizedBox(height: 16),
      for (final level in QualityLevel.values)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: PlasticButton(
            onTap: () {
              setState(() => _level = level);
              widget.onChanged(level);
            },
            selected: level == _level,
            radius: 18,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
            child: Row(children: [
              Icon(level == _level ? Icons.radio_button_checked : Icons.radio_button_unchecked, size: 22),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(level.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(level.description, style: const TextStyle(fontSize: 13)),
                ]),
              ),
            ]),
          ),
        ),
      const SizedBox(height: 6),
      PlasticButton(
        onTap: () => Navigator.of(context).pop(),
        gold: true,
        radius: 28,
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: const Center(child: Text('Fertig', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
      ),
    ]);
  }
}

class SendSheet extends StatefulWidget {
  const SendSheet({super.key, required this.file, required this.bytes, required this.pages, required this.level, this.sendToBelegerfassung});

  final XFile file;
  final int bytes;
  final int pages;
  final QualityLevel level;
  final Future<Verdict> Function()? sendToBelegerfassung;

  @override
  State<SendSheet> createState() => _SendSheetState();
}

class _SendSheetState extends State<SendSheet> {
  String _status = '';
  bool _sending = false;

  Future<void> _sendToBelegerfassung(Future<Verdict> Function() send) async {
    setState(() {
      _sending = true;
      _status = widget.pages == 1 ? 'Der Beleg wird gelesen …' : 'Der Stapel wird gelesen, das dauert bis zu einer Minute …';
    });
    try {
      final verdict = await send();
      if (!mounted) return;
      setState(() => _status = '');
      await showGlassSheet<void>(context, VerdictSheet(verdict: verdict));
    } on BelegerfassungException catch (error) {
      if (mounted) setState(() => _status = error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  Future<void> _share(String target) async {
    final box = context.findRenderObject() as RenderBox?;
    final result = await SharePlus.instance.share(ShareParams(
      files: [widget.file],
      title: widget.file.name,
      sharePositionOrigin: box == null ? null : box.localToGlobal(Offset.zero) & box.size,
    ));
    if (!mounted) return;
    setState(() => _status = switch (result.status) {
          ShareResultStatus.success => 'Geteilt.',
          ShareResultStatus.dismissed => '',
          ShareResultStatus.unavailable => 'Wähle im Teilen-Menü die App für $target.',
        });
  }

  @override
  Widget build(BuildContext context) {
    final targets = [
      (label: 'E-Mail', icon: Icons.mail_outline, colors: const [Color(0xFF2F6FE0), Color(0xFF1C3F9A)]),
      (label: 'WhatsApp', icon: Icons.chat_bubble_outline, colors: const [Color(0xFF2FB36A), Color(0xFF16804A)]),
      (label: 'Drive', icon: Icons.add_to_drive_outlined, colors: const [Color(0xFFE5B83E), Color(0xFF2F8F5A)]),
      (label: 'Weitere', icon: Icons.more_horiz, colors: const [Color(0xFFC9A56E), Color(0xFF6E5028)]),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('PDF ist fertig', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 4),
      const Text('Wähle, wohin das PDF gehen soll. Grün heißt: passt als Anhang. Es liegt auch unter „Meine PDFs“.',
          style: TextStyle(color: Palette.muted, fontSize: 14)),
      const SizedBox(height: 14),
      Glass(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            MetalText(megabytes(widget.bytes), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            const Spacer(),
            Text('${widget.pages} ${widget.pages == 1 ? 'Seite' : 'Seiten'} · ${widget.level.label}',
                style: const TextStyle(color: Palette.muted, fontSize: 13)),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 6, runSpacing: 6, children: [
            for (final provider in mailProviders) _ProviderChip(provider.name, fitsMailLimit(widget.bytes, provider.limitMegabytes)),
          ]),
        ]),
      ),
      const SizedBox(height: 16),
      Row(children: [
        for (final target in targets)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: PlasticButton(
                onTap: () => _share(target.label),
                radius: 18,
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 10),
                child: Column(children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(14),
                      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: target.colors),
                    ),
                    child: Icon(target.icon, color: Colors.white, size: 22),
                  ),
                  const SizedBox(height: 8),
                  Text(target.label, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ]),
              ),
            ),
          ),
      ]),
      if (widget.sendToBelegerfassung case final send?) ...[
        const SizedBox(height: 14),
        PlasticButton(
          gold: true,
          onTap: _sending ? null : () => _sendToBelegerfassung(send),
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 18),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            const Icon(Icons.receipt_long_outlined, color: Palette.night, size: 22),
            const SizedBox(width: 10),
            Text(_sending ? 'Wird gelesen …' : 'An Belegerfassung senden',
                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: Palette.night)),
          ]),
        ),
        const SizedBox(height: 6),
        const Text('Geht an die Demo der KI-Belegerfassung und wird dort ausgelesen.',
            textAlign: TextAlign.center, style: TextStyle(color: Palette.muted, fontSize: 12)),
      ],
      const SizedBox(height: 12),
      Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Palette.muted)),
    ]);
  }
}

class _ProviderChip extends StatelessWidget {
  const _ProviderChip(this.name, this.fits);

  final String name;
  final bool fits;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: fits ? Palette.goodBack : Palette.badBack,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: fits ? const Color(0x598CDCA0) : const Color(0x59F08C78)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(fits ? Icons.check : Icons.close, size: 13, color: fits ? Palette.goodText : Palette.badText),
        const SizedBox(width: 4),
        Text(name, style: TextStyle(fontSize: 12, color: fits ? Palette.goodText : Palette.badText)),
      ]),
    );
  }
}

class PrivacySheet extends StatelessWidget {
  const PrivacySheet({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const Text('Deine Dokumente bleiben bei dir', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
      const SizedBox(height: 10),
      const Text(
        'Fotos und PDFs werden nur auf diesem Handy verarbeitet. Nichts wird an einen Server geschickt, es gibt keine Werbung und keine Auswertung. Erst wenn du teilst, geht die Datei an die App, die du auswählst.',
        style: TextStyle(color: Palette.muted, fontSize: 15),
      ),
      const SizedBox(height: 10),
      const Text('„Meine PDFs“ liegen im Speicher dieser App. Löschen kannst du sie jederzeit einzeln.',
          style: TextStyle(color: Palette.muted, fontSize: 15)),
      const SizedBox(height: 18),
      PlasticButton(
        onTap: () => Navigator.of(context).pop(),
        gold: true,
        radius: 28,
        padding: const EdgeInsets.symmetric(vertical: 16),
        child: const Center(child: Text('Verstanden', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17))),
      ),
    ]);
  }
}

Future<bool> confirmDelete(BuildContext context, String what) async {
  final result = await showGlassSheet<bool>(
    context,
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text('$what löschen?', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800)),
      const SizedBox(height: 6),
      const Text('Das lässt sich nicht rückgängig machen.', style: TextStyle(color: Palette.muted)),
      const SizedBox(height: 18),
      Row(children: [
        Expanded(
          child: PlasticButton(
            onTap: () => Navigator.of(context).pop(false),
            radius: 26,
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: const Center(child: Text('Behalten', style: TextStyle(fontWeight: FontWeight.w600))),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: PlasticButton(
            onTap: () => Navigator.of(context).pop(true),
            gold: true,
            radius: 26,
            padding: const EdgeInsets.symmetric(vertical: 15),
            child: const Center(child: Text('Löschen', style: TextStyle(fontWeight: FontWeight.w800))),
          ),
        ),
      ]),
    ]),
  );
  return result ?? false;
}
