import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

const belegerfassungEndpoint = String.fromEnvironment('BELEGERFASSUNG_API');

bool get canSendToBelegerfassung => belegerfassungEndpoint.isNotEmpty;

const maxImageBytes = 5 * 1024 * 1024;
const maxStackBytes = 10 * 1024 * 1024;
const maxStackPages = 30;
const _timeout = Duration(seconds: 150);

const documentTypes = {
  'invoice': 'Rechnung',
  'credit_note': 'Gutschrift',
  'payment_reminder': 'Mahnung',
  'delivery_note': 'Lieferschein',
  'quote': 'Angebot',
  'purchase_order': 'Bestellung',
  'order_confirmation': 'Auftragsbestätigung',
  'contract': 'Vertrag',
  'termination': 'Kündigung',
  'receipt': 'Quittung',
  'bank_statement': 'Kontoauszug',
  'email': 'E-Mail',
  'fraudulent_invoice': 'Verdacht auf Scheinrechnung',
  'unrecognized': 'nicht erkannt',
};

const documentStatus = {'approved': 'gebucht', 'filed': 'abgelegt', 'needs_review': 'zur Prüfung'};

class BelegerfassungException implements Exception {
  BelegerfassungException(this.message);

  final String message;

  @override
  String toString() => message;
}

sealed class Verdict {
  Verdict({required this.models, required this.costUsd, required this.latencyMs});

  final List<String> models;
  final double costUsd;
  final int latencyMs;
}

class InvoiceVerdict extends Verdict {
  InvoiceVerdict.fromJson(Map<String, dynamic> json)
      : booked = json['status'] == 'approved',
        reasons = List<String>.from(json['reasons'] as List),
        documentType = documentTypes[json['document_type']] ?? json['document_type'] as String,
        vendor = json['vendor'] as String?,
        invoiceNumber = json['invoice_number'] as String?,
        net = (json['total_net'] as num?)?.toDouble(),
        tax = (json['total_tax'] as num?)?.toDouble(),
        gross = (json['total_gross'] as num?)?.toDouble(),
        summary = json['summary'] as String? ?? '',
        super(
          models: List<String>.from(json['models'] as List),
          costUsd: (json['cost_usd'] as num).toDouble(),
          latencyMs: (json['latency_ms'] as num).round(),
        );

  final bool booked;
  final List<String> reasons;
  final String documentType;
  final String? vendor;
  final String? invoiceNumber;
  final double? net;
  final double? tax;
  final double? gross;
  final String summary;
}

class StackDocument {
  StackDocument.fromJson(Map<String, dynamic> json)
      : pages = json['pages'].toString(),
        documentType = documentTypes[json['document_type']] ?? json['document_type'] as String,
        customer = json['customer'] as String?,
        status = documentStatus[json['status']] ?? json['status'] as String,
        needsReview = json['status'] == 'needs_review',
        reasons = List<String>.from(json['reasons'] as List? ?? const []);

  final String pages;
  final String documentType;
  final String? customer;
  final String status;
  final bool needsReview;
  final List<String> reasons;
}

class StackVerdict extends Verdict {
  StackVerdict.fromJson(Map<String, dynamic> json)
      : pages = (json['pages'] as num).round(),
        automatic = (json['automatic'] as num).round(),
        needsReview = (json['needs_review'] as num).round(),
        documents = [for (final d in json['documents'] as List) StackDocument.fromJson(d as Map<String, dynamic>)],
        super(
          models: List<String>.from(json['models'] as List),
          costUsd: (json['cost_usd'] as num).toDouble(),
          latencyMs: (json['latency_ms'] as num).round(),
        );

  final int pages;
  final int automatic;
  final int needsReview;
  final List<StackDocument> documents;
}

String newSessionId([Random? random]) {
  final source = random ?? Random.secure();
  return List.generate(16, (_) => source.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
}

Future<InvoiceVerdict> sendInvoiceImage(Uint8List jpeg, String session, {String endpoint = belegerfassungEndpoint}) async {
  if (jpeg.length > maxImageBytes) throw BelegerfassungException('Das Bild ist größer als 5 MB.');
  final json = await _post('$endpoint/pruefen', {'kind': 'image', 'data': base64Encode(jpeg), 'media_type': 'image/jpeg', 'session': session});
  return InvoiceVerdict.fromJson(json);
}

Future<StackVerdict> sendStack(Uint8List pdf, int pages, String session, {String endpoint = belegerfassungEndpoint}) async {
  if (pages > maxStackPages) throw BelegerfassungException('Ein Stapel darf höchstens $maxStackPages Seiten haben.');
  if (pdf.length > maxStackBytes) throw BelegerfassungException('Das PDF ist größer als 10 MB. Wähle eine kleinere Qualität.');
  final json = await _post('$endpoint/stapel', {'kind': 'pdf', 'data': base64Encode(pdf), 'session': session});
  if ((json['documents_count'] as num? ?? 0) == 0) throw BelegerfassungException('Im PDF wurden keine Dokumente erkannt.');
  return StackVerdict.fromJson(json);
}

Future<Map<String, dynamic>> _post(String url, Map<String, Object> body) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
  try {
    final request = await client.postUrl(Uri.parse(url)).timeout(_timeout);
    request.headers.contentType = ContentType.json;
    request.add(utf8.encode(jsonEncode(body)));
    final response = await request.close().timeout(_timeout);
    final text = await response.transform(utf8.decoder).join().timeout(_timeout);
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw BelegerfassungException('Die Belegerfassung hat keine lesbare Antwort geschickt (Status ${response.statusCode}).');
    }
    if (decoded is! Map<String, dynamic>) throw BelegerfassungException('Die Belegerfassung hat keine lesbare Antwort geschickt.');
    if (response.statusCode != HttpStatus.ok) {
      throw BelegerfassungException(decoded['problem'] as String? ?? 'Die Belegerfassung konnte den Beleg nicht lesen (Status ${response.statusCode}).');
    }
    return decoded;
  } on SocketException {
    throw BelegerfassungException('Keine Verbindung. Bitte prüfe das Internet und versuche es erneut.');
  } on HttpException {
    throw BelegerfassungException('Die Verbindung zur Belegerfassung ist abgebrochen.');
  } on TimeoutException {
    throw BelegerfassungException('Die Belegerfassung antwortet gerade nicht. Bitte später erneut versuchen.');
  } finally {
    client.close(force: true);
  }
}
