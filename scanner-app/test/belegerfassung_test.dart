import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:repocity_scan/belegerfassung/client.dart';
import 'package:repocity_scan/belegerfassung/verdict_sheet.dart';

const invoiceAnswer = {
  'saved': true,
  'status': 'approved',
  'reasons': <String>[],
  'document_type': 'invoice',
  'vendor': 'Stadtwerke Münster',
  'invoice_number': 'R-17',
  'total_net': 100.0,
  'total_tax': 19.0,
  'total_gross': 119.0,
  'summary': 'Stromrechnung',
  'models': ['Claude Haiku 5.5'],
  'cost_usd': 0.00048,
  'latency_ms': 1641,
};

const stackAnswer = {
  'pages': 3,
  'documents_count': 2,
  'automatic': 1,
  'needs_review': 1,
  'customers': 1,
  'documents': [
    {'pages': '1-2', 'page_count': 2, 'document_type': 'contract', 'customer': 'Bäckerei Rolf', 'status': 'filed', 'reasons': <String>[]},
    {'pages': '3', 'page_count': 1, 'document_type': 'invoice', 'customer': null, 'status': 'needs_review', 'reasons': ['Summen stimmen nicht']},
  ],
  'models': ['Claude Sonnet 5.5'],
  'cost_usd': 0.02,
  'latency_ms': 30000,
};

class FakeBelegerfassung {
  late HttpServer server;
  final requests = <(String, Map<String, dynamic>)>[];
  int status = 200;
  Object answer = invoiceAnswer;

  String get endpoint => 'http://${server.address.host}:${server.port}/api';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final body = jsonDecode(await utf8.decoder.bind(request).join()) as Map<String, dynamic>;
      requests.add((request.uri.path, body));
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(answer is String ? answer : jsonEncode(answer));
      await request.response.close();
    });
  }
}

void main() {
  late FakeBelegerfassung fake;
  setUp(() async {
    fake = FakeBelegerfassung();
    await fake.start();
  });
  tearDown(() => fake.server.close(force: true));

  test('a single page goes to the invoice check as a jpeg image with the session', () async {
    final verdict = await sendInvoiceImage(Uint8List.fromList([1, 2, 3]), 'abc', endpoint: fake.endpoint);
    final (path, body) = fake.requests.single;
    expect(path, '/api/pruefen');
    expect(body, {'kind': 'image', 'data': base64Encode([1, 2, 3]), 'media_type': 'image/jpeg', 'session': 'abc'});
    expect(verdict.booked, isTrue);
    expect(verdict.documentType, 'Rechnung');
    expect(verdict.gross, 119.0);
    expect(verdict.models, ['Claude Haiku 5.5']);
  });

  test('an invoice waiting for review keeps its reasons', () async {
    fake.answer = {...invoiceAnswer, 'status': 'needs_review', 'reasons': ['Absender unbekannt'], 'vendor': null, 'total_gross': null};
    final verdict = await sendInvoiceImage(Uint8List(1), 's', endpoint: fake.endpoint);
    expect(verdict.booked, isFalse);
    expect(verdict.reasons, ['Absender unbekannt']);
    expect(verdict.vendor, isNull);
    expect(verdict.gross, isNull);
  });

  test('several pages go to the stack reading as a pdf', () async {
    fake.answer = stackAnswer;
    final verdict = await sendStack(Uint8List.fromList([9]), 3, 's', endpoint: fake.endpoint);
    final (path, body) = fake.requests.single;
    expect(path, '/api/stapel');
    expect(body, {'kind': 'pdf', 'data': base64Encode([9]), 'session': 's'});
    expect(verdict.documents.map((d) => (d.pages, d.documentType, d.status, d.needsReview)), [
      ('1-2', 'Vertrag', 'abgelegt', false),
      ('3', 'Rechnung', 'zur Prüfung', true),
    ]);
    expect(verdict.needsReview, 1);
  });

  test('a stack without documents is reported instead of shown empty', () async {
    fake.answer = {...stackAnswer, 'documents_count': 0, 'documents': <Object>[]};
    expect(sendStack(Uint8List(1), 1, 's', endpoint: fake.endpoint),
        throwsA(isA<BelegerfassungException>().having((e) => e.message, 'message', 'Im PDF wurden keine Dokumente erkannt.')));
  });

  test('the problem text of a refused request reaches the user', () async {
    fake
      ..status = 413
      ..answer = {'problem': 'Die Datei ist zu groß.'};
    expect(sendInvoiceImage(Uint8List(1), 's', endpoint: fake.endpoint),
        throwsA(isA<BelegerfassungException>().having((e) => e.message, 'message', 'Die Datei ist zu groß.')));
  });

  test('a refused request without problem text names its status', () async {
    fake
      ..status = 502
      ..answer = '<html>Bad Gateway</html>';
    expect(sendInvoiceImage(Uint8List(1), 's', endpoint: fake.endpoint),
        throwsA(isA<BelegerfassungException>().having((e) => e.message, 'message', contains('Status 502'))));
  });

  test('an unreachable server is reported as missing connection', () async {
    final port = fake.server.port;
    await fake.server.close(force: true);
    expect(sendInvoiceImage(Uint8List(1), 's', endpoint: 'http://127.0.0.1:$port/api'),
        throwsA(isA<BelegerfassungException>().having((e) => e.message, 'message', startsWith('Keine Verbindung'))));
  });

  test('an image of exactly five megabytes is sent, one byte more is refused', () async {
    await sendInvoiceImage(Uint8List(maxImageBytes), 's', endpoint: fake.endpoint);
    expect(fake.requests, hasLength(1));
    expect(sendInvoiceImage(Uint8List(maxImageBytes + 1), 's', endpoint: fake.endpoint), throwsA(isA<BelegerfassungException>()));
  });

  test('a stack of exactly ten megabytes and thirty pages is sent, more is refused', () async {
    fake.answer = stackAnswer;
    await sendStack(Uint8List(maxStackBytes), maxStackPages, 's', endpoint: fake.endpoint);
    expect(fake.requests, hasLength(1));
    expect(sendStack(Uint8List(maxStackBytes + 1), 1, 's', endpoint: fake.endpoint), throwsA(isA<BelegerfassungException>()));
    expect(sendStack(Uint8List(1), maxStackPages + 1, 's', endpoint: fake.endpoint), throwsA(isA<BelegerfassungException>()));
  });

  test('session ids are 32 hexadecimal characters', () {
    expect(newSessionId(Random(1)), matches(RegExp(r'^[0-9a-f]{32}$')));
    expect(newSessionId(Random(1)), isNot(newSessionId(Random(2))));
  });

  test('amounts are written the German way', () {
    expect(euro(1234.5), '1.234,50 €');
    expect(euro(0.07), '0,07 €');
    expect(euro(-19), '-19,00 €');
    expect(euro(null), '–');
  });

  test('the download edition has no address and cannot send', () {
    expect(canSendToBelegerfassung, isFalse);
  });
}
