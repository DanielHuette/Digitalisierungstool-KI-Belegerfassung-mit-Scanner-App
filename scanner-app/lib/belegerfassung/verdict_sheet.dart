import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../ui/style.dart';
import 'client.dart';

const _sessionKey = 'belegerfassung-sitzung';

Future<String> belegerfassungSession() async {
  final preferences = await SharedPreferences.getInstance();
  final stored = preferences.getString(_sessionKey);
  if (stored != null) return stored;
  final created = newSessionId();
  await preferences.setString(_sessionKey, created);
  return created;
}

String euro(double? value) {
  if (value == null) return '–';
  final cents = (value * 100).round();
  final whole = (cents.abs() ~/ 100).toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => '.');
  return '${cents < 0 ? '-' : ''}$whole,${(cents.abs() % 100).toString().padLeft(2, '0')} €';
}

String _footer(Verdict verdict) {
  final cost = verdict.costUsd.toStringAsFixed(4).replaceAll('.', ',');
  final seconds = (verdict.latencyMs / 1000).toStringAsFixed(1).replaceAll('.', ',');
  return 'Gelesen von ${verdict.models.join(', danach ')} · Kosten $cost \$ · $seconds s';
}

class VerdictSheet extends StatelessWidget {
  const VerdictSheet({super.key, required this.verdict});

  final Verdict verdict;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.78),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...switch (verdict) {
            InvoiceVerdict invoice => _invoice(invoice),
            StackVerdict stack => _stack(stack),
          },
          const SizedBox(height: 12),
          Text(_footer(verdict), style: const TextStyle(color: Palette.muted, fontSize: 12)),
        ]),
      ),
    );
  }

  List<Widget> _invoice(InvoiceVerdict invoice) => [
        _Banner(good: invoice.booked, title: invoice.booked ? 'Gebucht' : 'Zur Prüfung an die Buchhaltung'),
        const SizedBox(height: 10),
        for (final reason in invoice.reasons.isEmpty ? ['Alle Angaben sicher erkannt, alle Regeln bestanden.'] : invoice.reasons)
          Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• $reason', style: const TextStyle(fontSize: 14))),
        const SizedBox(height: 12),
        Glass(
          child: Column(children: [
            _Row('Dokumentart', invoice.documentType),
            _Row('Absender', invoice.vendor ?? 'unbekannt'),
            _Row('Rechnungsnummer', invoice.invoiceNumber ?? '–'),
            _Row('Netto', euro(invoice.net)),
            _Row('Steuer', euro(invoice.tax)),
            _Row('Brutto', euro(invoice.gross)),
            if (invoice.summary.isNotEmpty) _Row('Kurzfassung', invoice.summary),
          ]),
        ),
      ];

  List<Widget> _stack(StackVerdict stack) => [
        _Banner(
          good: stack.needsReview == 0,
          title: '${stack.documents.length} ${stack.documents.length == 1 ? 'Dokument' : 'Dokumente'} in ${stack.pages} ${stack.pages == 1 ? 'Seite' : 'Seiten'}',
        ),
        const SizedBox(height: 10),
        Text('${stack.automatic} automatisch abgelegt oder gebucht, ${stack.needsReview} warten auf einen Menschen.',
            style: const TextStyle(fontSize: 14)),
        const SizedBox(height: 12),
        Glass(
          child: Column(children: [
            for (final document in stack.documents)
              _Row(
                'Seiten ${document.pages}',
                [document.documentType, ?document.customer, document.status, ...document.reasons].join(' · '),
                warn: document.needsReview,
              ),
          ]),
        ),
      ];
}

class _Banner extends StatelessWidget {
  const _Banner({required this.good, required this.title});

  final bool good;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: good ? Palette.goodBack : Palette.badBack,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: Palette.rim),
      ),
      child: Text(title, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: good ? Palette.goodText : Palette.badText)),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.label, this.value, {this.warn = false});

  final String label;
  final String value;
  final bool warn;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 120, child: Text(label, style: const TextStyle(color: Palette.muted, fontSize: 13))),
        Expanded(child: Text(value, style: TextStyle(fontSize: 14, color: warn ? Palette.badText : Palette.ink))),
      ]),
    );
  }
}
