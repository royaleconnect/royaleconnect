import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'marks_rules.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'config.dart';
import 'data.dart' show db;
import '../core/errors.dart';

/// Fee receipts and report cards as A4 PDFs, made on the phone from the school's data.
/// Each carries a QR code that opens the public /verify page, so anyone can check it is genuine.

// ---------------------------------------------------------------- school details (from school_setting)
class SchoolInfo {
  final String name, address, email, phone, affiliation, code;
  final int internalMax;
  const SchoolInfo({required this.name, required this.address, required this.email, required this.phone, required this.affiliation, required this.code, required this.internalMax});
}

Future<SchoolInfo> loadSchoolInfo() async {
  final rows = await db.from('school_setting').select('key,value')
      .inFilter('key', ['school_name', 'school_address', 'school_email', 'school_phone', 'cbse_affiliation_no', 'cbse_school_code', 'internal_assessment_max']);
  String v(String k, String d) {
    for (final r in rows) {
      if (r['key'] == k && (r['value'] as String).trim().isNotEmpty) return (r['value'] as String).trim();
    }
    return d;
  }
  return SchoolInfo(
    name: v('school_name', AppConfig.schoolName),
    address: v('school_address', 'Kalyan Nagar · 6th ‘B’ Main, II Block, HRBR Layout, Bengaluru 560043'),
    email: v('school_email', ''),
    phone: v('school_phone', AppConfig.officePhones),
    affiliation: v('cbse_affiliation_no', ''),
    code: v('cbse_school_code', ''),
    internalMax: int.tryParse(v('internal_assessment_max', '20')) ?? 20,
  );
}

// ---------------------------------------------------------------- look
const _crimson = PdfColor.fromInt(0xFF7E0A10);
const _gold = PdfColor.fromInt(0xFFB8963E);
const _cream = PdfColor.fromInt(0xFFFAF7F1);
const _creamLine = PdfColor.fromInt(0xFFE6DCCB);
const _line = PdfColor.fromInt(0xFFECE5D8);
const _muted = PdfColor.fromInt(0xFF6B6470);
const _ink = PdfColor.fromInt(0xFF1D1A1F);
const _green = PdfColor.fromInt(0xFF1E7F4F);
const _greenTint = PdfColor.fromInt(0xFFE9F5EE);
const _goldTint = PdfColor.fromInt(0xFFFAF3E3);

class _Kit {
  final pw.Font base, bold, serif;
  final bool rupee;          // the font has the ₹ sign
  final pw.MemoryImage? logo;
  final SchoolInfo school;
  _Kit(this.base, this.bold, this.serif, this.rupee, this.logo, this.school);

  String money(num n) => '${rupee ? '₹' : 'Rs. '}${NumberFormat('#,##,##0.00', 'en_IN').format(n)}';
  String plain(num n) => NumberFormat('#,##,##0.00', 'en_IN').format(n);
}

Future<_Kit> _kit() async {
  pw.Font base, bold, serif; var rupee = true;
  try {
    base = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Regular.ttf'));
    bold = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSans-Bold.ttf'));
    serif = pw.Font.ttf(await rootBundle.load('assets/fonts/NotoSerif-Bold.ttf'));
  } catch (_) {
    base = pw.Font.helvetica(); bold = pw.Font.helveticaBold(); serif = pw.Font.timesBold(); rupee = false;
  }
  pw.MemoryImage? logo;
  try {
    logo = pw.MemoryImage((await rootBundle.load('assets/images/logo.png')).buffer.asUint8List());
  } catch (_) {}
  return _Kit(base, bold, serif, rupee, logo, await loadSchoolInfo());
}

pw.Widget _header(_Kit k, {bool contact = true, pw.MemoryImage? badge}) {
  final s = k.school;
  final reach = [if (contact && s.email.isNotEmpty) s.email, if (contact && s.phone.isNotEmpty) s.phone].join(' · ');
  return pw.Container(
    padding: const pw.EdgeInsets.only(bottom: 10),
    decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _gold, width: 2))),
    child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
      if (k.logo != null) pw.Image(k.logo!, height: 50),
      pw.SizedBox(width: 12),
      pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        pw.Text(s.name, style: pw.TextStyle(font: k.serif, fontSize: 15.5, color: _crimson)),
        pw.SizedBox(height: 3),
        pw.Text(s.address, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
        if (reach.isNotEmpty) pw.Text(reach, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
      ])),
      if (badge != null) pw.Padding(padding: const pw.EdgeInsets.only(right: 8), child: pw.Image(badge, height: 44)),
      if (s.affiliation.isNotEmpty) pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
        pw.Text('Affiliated to CBSE', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
        pw.Text('Affiliation No. ${s.affiliation}', style: pw.TextStyle(font: k.bold, fontSize: 8)),
        if (s.code.isNotEmpty) pw.Text('School Code ${s.code}', style: pw.TextStyle(font: k.bold, fontSize: 8)),
      ]),
    ]),
  );
}

pw.Widget _title(_Kit k, String title, String sub) => pw.Padding(
  padding: const pw.EdgeInsets.only(top: 12, bottom: 10),
  child: pw.Center(child: pw.Column(children: [
    pw.Text(title, style: pw.TextStyle(font: k.serif, fontSize: 14.5, letterSpacing: 2, color: _ink)),
    pw.SizedBox(height: 2),
    pw.Text(sub, style: pw.TextStyle(font: k.bold, fontSize: 8.5, letterSpacing: 1, color: _crimson)),
  ])),
);

pw.Widget _infoBox(_Kit k, List<(String, String)> items) {
  pw.Widget key(String t) => pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2.5), child: pw.Text(t, style: const pw.TextStyle(fontSize: 8.5, color: _muted)));
  pw.Widget val(String t) => pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2.5), child: pw.Text(t, style: pw.TextStyle(font: k.bold, fontSize: 9)));
  final rows = <pw.TableRow>[];
  for (var i = 0; i < items.length; i += 2) {
    final a = items[i];
    final b = i + 1 < items.length ? items[i + 1] : ('', '');
    rows.add(pw.TableRow(children: [key(a.$1), val(a.$2), key(b.$1), val(b.$2)]));
  }
  return pw.Container(
    padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 7),
    decoration: pw.BoxDecoration(color: _cream, border: pw.Border.all(color: _creamLine, width: .8), borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Table(columnWidths: const {0: pw.FixedColumnWidth(78), 1: pw.FlexColumnWidth(), 2: pw.FixedColumnWidth(70), 3: pw.FlexColumnWidth()}, children: rows),
  );
}

pw.Widget _cell(_Kit k, String t, {pw.TextAlign align = pw.TextAlign.center, bool bold = false, PdfColor? color, double size = 9}) => pw.Padding(
  padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4.5),
  child: pw.Text(t, textAlign: align, style: pw.TextStyle(font: bold ? k.bold : k.base, fontSize: size, color: color ?? _ink)),
);

pw.TableRow _headRow(_Kit k, List<String> labels, {int leftAligned = 1}) => pw.TableRow(
  decoration: const pw.BoxDecoration(color: _crimson),
  children: [for (final (i, l) in labels.indexed) _cell(k, l, bold: true, color: PdfColors.white, size: 8, align: i < leftAligned ? pw.TextAlign.left : pw.TextAlign.center)],
);

pw.TableRow _row(_Kit k, List<String> cells, {int leftAligned = 1, bool total = false, int boldCol = -1, pw.TextAlign? lastAlign}) => pw.TableRow(
  decoration: total
      ? const pw.BoxDecoration(color: _goldTint, border: pw.Border(top: pw.BorderSide(color: _gold, width: 1.2)))
      : const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: .6))),
  children: [for (final (i, c) in cells.indexed) _cell(k, c, bold: total || i == boldCol || (i == 0 && leftAligned > 0), align: i < leftAligned ? pw.TextAlign.left : (i == cells.length - 1 && lastAlign != null ? lastAlign : pw.TextAlign.center))],
);

pw.Widget _section(_Kit k, String t) => pw.Padding(padding: const pw.EdgeInsets.only(top: 6, bottom: 4), child: pw.Text(t, style: pw.TextStyle(font: k.serif, fontSize: 10.5, color: _crimson)));

pw.Widget _verifyFoot(_Kit k, String url, List<String> lines) => pw.Container(
  padding: const pw.EdgeInsets.only(top: 8),
  decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _creamLine, width: .8))),
  child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
    pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: url, width: 56, height: 56, drawText: false),
    pw.SizedBox(width: 12),
    pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [for (final l in lines) pw.Text(l, style: const pw.TextStyle(fontSize: 8, color: _muted))])),
  ]),
);

pw.ThemeData _theme(_Kit k) => pw.ThemeData.withFont(base: k.base, bold: k.bold);

String _dmy(String? iso) => iso == null ? '' : DateFormat('d MMM yyyy').format(DateTime.parse(iso).toLocal());

// ---------------------------------------------------------------- amount in words (Indian system)
const _ones = ['', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine', 'Ten', 'Eleven', 'Twelve', 'Thirteen', 'Fourteen', 'Fifteen', 'Sixteen', 'Seventeen', 'Eighteen', 'Nineteen'];
const _tens = ['', '', 'Twenty', 'Thirty', 'Forty', 'Fifty', 'Sixty', 'Seventy', 'Eighty', 'Ninety'];
String _two(int n) => n < 20 ? _ones[n] : '${_tens[n ~/ 10]}${n % 10 > 0 ? ' ${_ones[n % 10]}' : ''}';
String _three(int n) => n >= 100 ? '${_ones[n ~/ 100]} Hundred${n % 100 > 0 ? ' ${_two(n % 100)}' : ''}' : _two(n);
String _words(int n) {
  final parts = <String>[];
  final crore = n ~/ 10000000; n %= 10000000;
  final lakh = n ~/ 100000; n %= 100000;
  final thousand = n ~/ 1000; n %= 1000;
  if (crore > 0) parts.add('${_words(crore)} Crore');
  if (lakh > 0) parts.add('${_two(lakh)} Lakh');
  if (thousand > 0) parts.add('${_two(thousand)} Thousand');
  if (n > 0) parts.add(_three(n));
  return parts.join(' ');
}
String rupeesInWords(num amount) {
  final r = amount.floor();
  final p = ((amount - r) * 100).round();
  return 'Rupees ${r == 0 ? 'Zero' : _words(r)}${p > 0 ? ' and ${_words(p)} Paise' : ''} only';
}

// ---------------------------------------------------------------- shared lookups
Future<Map<String, dynamic>> _student(String id) async =>
    await db.from('student').select('full_name,admission_no,dob,father_name,mother_name').eq('id', id).single();

Future<Map<String, dynamic>?> _enrolment(String studentId, String? yearId) async {
  var q = db.from('enrolment').select('is_current,section:section_id(name,grade:grade_id(id,code,name)),academic_year!inner(id,is_current,label)').eq('student_id', studentId);
  q = yearId == null ? q.eq('is_current', true) : q.eq('academic_year_id', yearId);
  return await q.maybeSingle();
}

String _cls(Map<String, dynamic>? e) => e == null ? '' : '${e['section']?['grade']?['code'] ?? ''} – ${e['section']?['name'] ?? ''}';

String verifyUrl(String kind, String id) => '${AppConfig.webUrl}/verify?$kind=$id';

// ---------------------------------------------------------------- FEE RECEIPT
const _modes = {'upi': 'UPI', 'card': 'Card', 'netbanking': 'Net banking', 'wallet': 'Wallet', 'cash': 'Cash', 'cheque': 'Cheque', 'neft': 'NEFT / bank transfer', 'other': 'Other'};

Future<Uint8List> buildReceiptPdf(String paymentId) async {
  final p = await db.from('payment')
      .select('id,student_id,amount,mode,status,receipt_no,gateway,gateway_payment_id,paid_at,collected_by,payment_line(amount,fee_ledger:fee_ledger_id(title,due_on))')
      .eq('id', paymentId).single();
  if (p['status'] != 'success') throw 'This payment is not confirmed yet, so there is no receipt.';
  final sid = p['student_id'] as String;
  final k = await _kit();
  final st = await _student(sid);
  final en = await _enrolment(sid, null);
  final pending = await db.from('fee_ledger').select('amount,concession,due_on')
      .eq('student_id', sid).eq('status', 'pending').order('due_on', ascending: true);
  final balance = pending.fold<num>(0, (a, r) => a + (r['amount'] as num) - ((r['concession'] ?? 0) as num));
  final nextDue = pending.isEmpty ? null : pending.first['due_on'] as String?;
  final lines = List<Map<String, dynamic>>.from(p['payment_line'] ?? const []);
  final amount = p['amount'] as num;
  final online = p['collected_by'] == null;
  final mode = _modes[p['mode']] ?? '${p['mode']}';
  final year = '${en?['academic_year']?['label'] ?? AppConfig.academicYearLabel}';

  final doc = pw.Document(title: 'Fee receipt ${p['receipt_no']}', author: k.school.name, theme: _theme(k));
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(40, 36, 40, 36),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      _header(k),
      _title(k, 'FEE RECEIPT', 'ACADEMIC YEAR $year'),
      _infoBox(k, [
        ('Receipt No.', '${p['receipt_no'] ?? ''}'), ('Date', p['paid_at'] == null ? '' : DateFormat('d MMM yyyy, h:mm a').format(DateTime.parse(p['paid_at']).toLocal())),
        ('Student', (st['full_name'] as String).toUpperCase()), ('Class', _cls(en)),
        ('Admission No.', '${st['admission_no'] ?? ''}'), ('Father', '${st['father_name'] ?? ''}'),
        ('', ''), ('Mother', '${st['mother_name'] ?? ''}'),
      ]),
      pw.SizedBox(height: 12),
      pw.Table(columnWidths: const {0: pw.FixedColumnWidth(28), 1: pw.FlexColumnWidth(), 2: pw.FixedColumnWidth(100)}, children: [
        _headRow(k, ['#', 'Particulars', 'Amount (${k.rupee ? '₹' : 'Rs.'})'], leftAligned: 2),
        for (final (i, l) in lines.indexed) _row(k, ['${i + 1}', '${l['fee_ledger']?['title'] ?? 'Fee'}', k.plain(l['amount'] as num)], leftAligned: 2, lastAlign: pw.TextAlign.right),
        if (lines.isEmpty) _row(k, ['1', 'School fees', k.plain(amount)], leftAligned: 2, lastAlign: pw.TextAlign.right),
        _row(k, ['', 'Total paid', k.plain(amount)], leftAligned: 2, total: true, lastAlign: pw.TextAlign.right),
      ]),
      pw.SizedBox(height: 12),
      pw.Container(
        padding: const pw.EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: pw.BoxDecoration(color: _greenTint, border: pw.Border.all(color: const PdfColor.fromInt(0xFFBFE0CC), width: .8), borderRadius: pw.BorderRadius.circular(6)),
        child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.center, children: [
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text('Amount received', style: const pw.TextStyle(fontSize: 8, color: _muted)),
            pw.Text(k.money(amount), style: pw.TextStyle(font: k.bold, fontSize: 16, color: _green)),
            pw.Text(rupeesInWords(amount), style: const pw.TextStyle(fontSize: 8, color: _muted)),
          ])),
          pw.Transform.rotate(angle: .2, child: pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 2),
            decoration: pw.BoxDecoration(border: pw.Border.all(color: _green, width: 2), borderRadius: pw.BorderRadius.circular(5)),
            child: pw.Text('PAID', style: pw.TextStyle(font: k.bold, fontSize: 18, letterSpacing: 3, color: _green)),
          )),
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
            pw.Text('Balance due for the year (as on ${DateFormat('d MMM yyyy').format(DateTime.now())})', style: const pw.TextStyle(fontSize: 8, color: _muted)),
            pw.Text(k.money(balance), style: pw.TextStyle(font: k.bold, fontSize: 16, color: balance > 0 ? _crimson : _green)),
            pw.Text(balance > 0 && nextDue != null ? 'Next instalment due: ${_dmy(nextDue)}' : 'All fees for the year are paid', style: const pw.TextStyle(fontSize: 8, color: _muted)),
          ])),
        ]),
      ),
      pw.SizedBox(height: 12),
      pw.Table(columnWidths: const {0: pw.FixedColumnWidth(110), 1: pw.FlexColumnWidth()}, children: [
        for (final (a, b) in [
          ('Payment mode', online ? 'Online — $mode' : mode),
          if ((p['gateway_payment_id'] ?? '').toString().isNotEmpty) ('Transaction ref.', '${p['gateway_payment_id']}'),
          ('Received by', online ? 'Royale Connect app (online)' : 'School office'),
        ]) pw.TableRow(children: [
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: pw.Text(a, style: const pw.TextStyle(fontSize: 9, color: _muted))),
          pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: pw.Text(b, style: pw.TextStyle(font: k.bold, fontSize: 9))),
        ]),
      ]),
      pw.SizedBox(height: 16),
      _verifyFoot(k, verifyUrl('p', p['id']), [
        'Scan to check this receipt on the school’s system.',
        'This is a computer-generated receipt and does not need a signature.',
        'Fees once paid are not refundable. Please keep this receipt for your records.',
      ]),
    ]),
  ));
  return doc.save();
}

// ---------------------------------------------------------------- REPORT CARD
class _Grades {
  final List<Map<String, dynamic>> scale;
  _Grades(this.scale);
  String of(num pct) {
    // highest first: the first grade whose "from" the mark reaches (no gaps between two grades)
    for (final g in scale) {
      if (pct >= (g['min_pct'] as num)) return g['grade_label'];
    }
    if (scale.isNotEmpty) return scale.last['grade_label'];
    return cbseGrade(pct);
  }
  String legend() {
    if (scale.isEmpty) return '91–100 A1 · 81–90 A2 · 71–80 B1 · 61–70 B2 · 51–60 C1 · 41–50 C2 · 33–40 D · below 33 E';
    return scale.map((g) => (g['min_pct'] as num) <= 0 ? 'below ${(g['max_pct'] as num).ceil()} ${g['grade_label']}' : '${(g['min_pct'] as num).ceil()}–${(g['max_pct'] as num).floor()} ${g['grade_label']}').join(' · ');
  }
}

String _fmt(num? v) => v == null ? '—' : (v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1));

/// Everything one report card needs (read once, so a whole class can be loaded side by side).
class _CardData {
  final Map<String, dynamic> rc, st, data; final Map<String, dynamic>? en; final _Grades grades;
  _CardData(this.rc, this.st, this.en, this.grades, this.data);
}

Future<_CardData> _loadCard(String reportCardId) async {
  final rc = await db.from('report_card')
      .select('id,student_id,academic_year_id,term,status,working_days,days_present,height_cm,weight_kg,remarks,co_scholastic,published_at,academic_year:academic_year_id(label)')
      .eq('id', reportCardId).single();
  final sid = rc['student_id'] as String;
  final yearId = rc['academic_year_id'] as String;
  final r = await Future.wait<dynamic>([
    _student(sid), _enrolment(sid, yearId),
    db.from('grading_scale').select('min_pct,max_pct,grade_label').eq('academic_year_id', yearId).order('min_pct', ascending: false),
    // families cannot read raw marks, so everything comes through report_card_data (only for a card the viewer may see)
    db.rpc('report_card_data', params: {'rc_id': reportCardId}),
  ]);
  return _CardData(rc, Map<String, dynamic>.from(r[0] as Map), r[1] == null ? null : Map<String, dynamic>.from(r[1] as Map),
      _Grades(List<Map<String, dynamic>>.from(r[2] as List)), Map<String, dynamic>.from(r[3] as Map));
}

/// One subject of a report card, as the phone shows it.
class CardLine {
  final String subject, grade; final num? got; final num max; final bool absent;
  /// the parts of the internal assessment and the written paper: (name, marks, out of)
  final List<(String, String, String)> parts;
  const CardLine(this.subject, this.got, this.max, this.grade, this.absent, this.parts);
}

/// A report card for reading on a phone: one line for each subject and the total. The PDF stays the official copy.
class CardSummary {
  final String id, term, year, remarks; final bool isTest;
  final List<CardLine> main, other;       // other = third language and skill subjects (not in the total)
  final num got, max; final String? grade;
  final num? workingDays, daysPresent;
  final List<(String, String)> co;        // co-scholastic: (area, grade)
  const CardSummary({required this.id, required this.term, required this.year, required this.remarks, required this.isTest, required this.main, required this.other,
    required this.got, required this.max, required this.grade, required this.workingDays, required this.daysPresent, required this.co});
}

/// Reads one report card and works out its lines with the same rules as the printed card.
Future<CardSummary> loadCardSummary(String reportCardId) async {
  final c = await _loadCard(reportCardId);
  final rc = c.rc, data = c.data, grades = c.grades;
  final exams = List<Map<String, dynamic>>.from(data['exams'] ?? const []);
  final exam = exams.where((e) => e['id'] == data['main_exam']).firstOrNull ?? exams.firstOrNull;
  final gno = (data['grade_no'] ?? 0) as int;
  final l2 = data['l2'] as String?, l3 = data['l3'] as String?;
  final isTest = exam?['kind'] == 'test';
  final marks = {for (final m in List<Map<String, dynamic>>.from(data['marks'] ?? const [])) if (m['exam_id'] == exam?['id']) m['subject_id'] as String: m};
  final papers = [for (final p in List<Map<String, dynamic>>.from(data['papers'] ?? const [])) if (p['exam_id'] == exam?['id'] && takesSubject(l2, l3, '${p['subject']}', grp: data['grp'] as String?, el: data['el'] as String?)) p];
  num mi(Map p) => (p['mi'] as num?) ?? (isTest ? 0 : (exam?['max_marks'] as num? ?? 100) >= 100 ? 20 : 0);
  num me(Map p) => (p['me'] as num?) ?? ((exam?['max_marks'] as num? ?? 100) - mi(p));
  final main = <CardLine>[], other = <CardLine>[];
  num got = 0, max = 0; var counted = 0;
  for (final p in papers) {
    final where = cardPart(gno, '${p['part'] ?? 'main'}', '${p['subject']}', l3);
    final m = marks[p['subject_id']];
    final ab = m?['absent'] == true;
    final i = m?['internal'] as num?, e = ab ? null : m?['external'] as num?;
    final has = i != null || e != null || ab;
    final t = (i ?? 0) + (e ?? 0), mx = mi(p) + me(p);
    final pv = m?['parts'] is Map ? Map<String, dynamic>.from(m!['parts'] as Map) : const <String, dynamic>{};
    final (li, le) = markLabels(gno, '${p['part'] ?? 'main'}');
    final parts = <(String, String, String)>[
      for (final x in partsOf(p)) (x.$1, pv[x.$1] == null ? '—' : fmtMark(pv[x.$1] as num), fmtMark(x.$2)),
      if (partsOf(p).isEmpty && mi(p) > 0) (li, i == null ? '—' : fmtMark(i), fmtMark(mi(p))),
      if (mi(p) > 0) (le, ab ? 'AB' : e == null ? '—' : fmtMark(e), fmtMark(me(p))),
    ];
    final line = CardLine('${p['subject']}', has ? t : null, mx, ab ? 'Absent' : has && mx > 0 ? grades.of(t * 100 / mx) : 'Not assessed', ab, parts);
    if (where == 'main') { main.add(line); if (has) { got += t; max += mx; counted++; } } else { other.add(line); }
  }
  final co = rc['co_scholastic'] is Map ? Map<String, dynamic>.from(rc['co_scholastic']) : <String, dynamic>{};
  co.remove('Work Education');
  return CardSummary(id: reportCardId, term: '${rc['term']}', year: '${rc['academic_year']?['label'] ?? ''}', remarks: '${rc['remarks'] ?? ''}'.trim(), isTest: isTest,
    main: main, other: other, got: got, max: max, grade: !isTest && counted > 0 && max > 0 ? grades.of(got * 100 / max) : null,
    workingDays: rc['working_days'] as num?, daysPresent: rc['days_present'] as num?,
    co: isTest ? const [] : [for (final e in co.entries) if ('${e.value}'.trim().isNotEmpty) (e.key, '${e.value}')]);
}

/// The CBSE logo the school uploaded in School rules (null when there is none).
Future<pw.MemoryImage?> _cbseLogo() async {
  try {
    final r = await db.from('school_picture').select('data').eq('key', 'cbse_logo').maybeSingle();
    final d = (r?['data'] ?? '').toString();
    return d.isEmpty ? null : pw.MemoryImage(base64Decode(d));
  } catch (_) { return null; }
}

/// One report card. [header] false leaves the top empty for the school's pre-printed paper.
Future<Uint8List> buildReportCardPdf(String reportCardId, {bool? header}) => buildReportCardsPdf([reportCardId], header: header);

/// Many report cards in one file (Print the whole class), in the order given.
Future<Uint8List> buildReportCardsPdf(List<String> ids, {bool? header}) async {
  final k = await _kit();
  final cbse = await _cbseLogo();
  final cards = <_CardData>[];
  for (var i = 0; i < ids.length; i += 6) {
    cards.addAll(await Future.wait([for (final id in ids.skip(i).take(6)) _loadCard(id)]));
  }
  final doc = pw.Document(title: cards.length == 1 ? 'Report card – ${cards.first.st['full_name']}' : 'Report cards', author: k.school.name, theme: _theme(k));
  for (final c in cards) { _addCard(doc, k, c, header: header, cbse: cbse); }
  return doc.save();
}

void _addCard(pw.Document doc, _Kit k, _CardData c, {bool? header, pw.MemoryImage? cbse}) {
  final rc = c.rc, st = c.st, en = c.en, grades = c.grades, data = c.data;
  final term = rc['term'] as String;
  final exams = List<Map<String, dynamic>>.from(data['exams'] ?? const []);
  final exam = exams.where((e) => e['id'] == data['main_exam']).firstOrNull ?? exams.firstOrNull;
  final gno = (data['grade_no'] ?? 0) as int;
  final l2 = data['l2'] as String?, l3 = data['l3'] as String?;
  final isTest = exam?['kind'] == 'test';
  final withHeader = header ?? ('${data['header'] ?? 'on'}' != 'off');
  final showCbse = '${data['cbse'] ?? 'on'}' != 'off' ? cbse : null;
  final marks = {for (final m in List<Map<String, dynamic>>.from(data['marks'] ?? const [])) if (m['exam_id'] == exam?['id']) m['subject_id'] as String: m};
  final papers = [for (final p in List<Map<String, dynamic>>.from(data['papers'] ?? const [])) if (p['exam_id'] == exam?['id'] && takesSubject(l2, l3, '${p['subject']}', grp: data['grp'] as String?, el: data['el'] as String?)) p];
  // old papers without their own maximum: the exam's (internal 20 for a term exam)
  num mi(Map p) => (p['mi'] as num?) ?? (isTest ? 0 : (exam?['max_marks'] as num? ?? 100) >= 100 ? 20 : 0);
  num me(Map p) => (p['me'] as num?) ?? ((exam?['max_marks'] as num? ?? 100) - mi(p));
  final groups = <String, List<Map<String, dynamic>>>{'main': [], 'r3': [], 'skill': []};
  for (final p in papers) { groups[cardPart(gno, '${p['part'] ?? 'main'}', '${p['subject']}', l3)]!.add(p); }

  String subjectName(String s) {
    final n = s.toUpperCase();
    if (gno < 1 || gno > 10) return n;
    if (s.toLowerCase() == 'english') return 'ENGLISH';
    if ((l2 ?? '').toLowerCase() == s.toLowerCase()) return 'II LANG $n';
    if ((l3 ?? '').toLowerCase() == s.toLowerCase()) return gno <= 5 ? 'ADD. LANG $n' : 'III LANG $n';
    return n;
  }

  // Part 1 with the internal assessment in its parts: SUBJECT | PA | MA | … | TOTAL | WRITTEN | TOTAL | GRADE
  pw.Widget partsTable(List<Map<String, dynamic>> list) {
    final cols = <(String, num)>[];
    for (final p in list) { for (final c in partsOf(p)) { if (!cols.any((x) => x.$1 == c.$1)) cols.add(c); } }
    final sameW = list.every((p) => me(p) == me(list.first)), sameI = list.every((p) => mi(p) == mi(list.first));
    final head = <String>['Subject', for (final c in cols) c.$1, sameI ? 'Internal (${fmtMark(mi(list.first))})' : 'Internal',
      sameW ? 'Written (${fmtMark(me(list.first))})' : 'Written', 'Total (100)', 'Grade'];
    num got = 0, max = 0; var counted = 0;
    final rows = <List<String>>[];
    for (final p in list) {
      final m = marks[p['subject_id']];
      final ab = m?['absent'] == true;
      final i = m?['internal'] as num?, e = ab ? null : m?['external'] as num?;
      final pv = m?['parts'] is Map ? Map<String, dynamic>.from(m!['parts'] as Map) : const <String, dynamic>{};
      final mine = {for (final c in partsOf(p)) c.$1};
      final has = i != null || e != null || ab;
      final t = (i ?? 0) + (e ?? 0), mx = mi(p) + me(p);
      if (has) { got += t; max += mx; counted++; }
      rows.add([subjectName('${p['subject']}'),
        for (final c in cols) !mine.contains(c.$1) ? '' : pv[c.$1] == null ? '—' : fmtMark(pv[c.$1] as num),
        i == null ? '—' : fmtMark(i), ab ? 'AB' : e == null ? '—' : fmtMark(e),
        has ? fmtMark(t) : '—', ab ? 'Absent' : has && mx > 0 ? grades.of(t * 100 / mx) : 'Not assessed']);
    }
    final widths = <int, pw.TableColumnWidth>{0: const pw.FlexColumnWidth(3.4)};
    for (var i = 1; i <= cols.length; i++) { widths[i] = const pw.FlexColumnWidth(.8); }
    for (var i = cols.length + 1; i < head.length; i++) { widths[i] = const pw.FlexColumnWidth(1.35); }
    return pw.Table(columnWidths: widths, children: [
      _headRow(k, head),
      for (final r in rows) _row(k, r, boldCol: head.length - 2),
      if (counted > 0) _row(k, ['Total', for (final _ in cols) '', '', '', '${fmtMark(got)} / ${fmtMark(max)}', grades.of(got * 100 / max)], total: true),
    ]);
  }

  // one table: Internals + Written (or Theory + Practical), Total and Grade; tests: one mark
  pw.Widget table(List<Map<String, dynamic>> list, {bool withTotal = true, bool result = false}) {
    final two = list.any((p) => mi(p) > 0);
    final (li, le) = markLabels(gno, '${list.first['part'] ?? 'main'}');
    final theoryFirst = li == 'Practical';
    final same = list.every((p) => mi(p) == mi(list.first) && me(p) == me(list.first));
    String h(String l, num m) => same ? '$l (${fmtMark(m)})' : l;
    final head = <String>['Subject',
      if (two) ...(theoryFirst ? [h(le, me(list.first)), h(li, mi(list.first))] : [h(li, mi(list.first)), h(le, me(list.first))]) else h('Marks', me(list.first)),
      if (two) same ? 'Total (${fmtMark(mi(list.first) + me(list.first))})' : 'Total', 'Grade', if (result) 'Result'];
    num got = 0, max = 0; var counted = 0;
    final rows = <List<String>>[];
    for (final p in list) {
      final m = marks[p['subject_id']];
      final ab = m?['absent'] == true;
      final i = m?['internal'] as num?, e = ab ? null : m?['external'] as num?;
      final has = i != null || e != null || ab;
      final t = (i ?? 0) + (e ?? 0), mx = mi(p) + me(p);
      String c(num? v, num m) => v == null ? '—' : same ? fmtMark(v) : '${fmtMark(v)} / ${fmtMark(m)}';
      if (has) { got += t; max += mx; counted++; }
      rows.add([subjectName('${p['subject']}'),
        if (two) ...(theoryFirst ? [ab ? 'AB' : c(e, me(p)), c(i, mi(p))] : [c(i, mi(p)), ab ? 'AB' : c(e, me(p))]) else (ab ? 'AB' : c(e, me(p))),
        if (two) has ? fmtMark(t) : '—', ab ? 'Absent' : has && mx > 0 ? grades.of(t * 100 / mx) : 'Not assessed',
        if (result) ab ? '—' : has && mx > 0 ? (t * 100 / mx >= 33 ? 'QUALIFIED' : 'RE-ASSESSMENT') : '—']);
    }
    final widths = <int, pw.TableColumnWidth>{0: const pw.FlexColumnWidth(3)};
    for (var i = 1; i < head.length; i++) { widths[i] = const pw.FlexColumnWidth(1.3); }
    return pw.Table(columnWidths: widths, children: [
      _headRow(k, head),
      for (final r in rows) _row(k, r, boldCol: two ? 3 : 1),
      if (withTotal && counted > 0) _row(k, ['Total', if (two) ...['', ''] else '${fmtMark(got)} / ${fmtMark(max)}', if (two) '${fmtMark(got)} / ${fmtMark(max)}', grades.of(got * 100 / max), if (result) ''], total: true),
    ]);
  }

  final co = rc['co_scholastic'] is Map ? Map<String, dynamic>.from(rc['co_scholastic']) : <String, dynamic>{};
  co.remove('Work Education');   // not part of RCIS's co-scholastic areas
  String coOf(String area) { for (final e in co.entries) { if (e.key.trim().toLowerCase() == area.trim().toLowerCase()) return '${e.value}'; } return '—'; }
  final areas = [for (final a in '${data['co_areas'] ?? ''}'.split(',')) if (a.trim().isNotEmpty) a.trim()];
  final life = [for (final a in '${data['life'] ?? ''}'.split('|')) if (a.trim().isNotEmpty) a.trim()];
  final known = {for (final a in [...areas, ...life]) a.toLowerCase()};
  final extra = [for (final e in co.keys) if (!known.contains(e.trim().toLowerCase())) e];   // areas filled in before the list changed
  final three = (data['scale'] ?? 5) == 3;
  final wd = rc['working_days'] as num?, dp = rc['days_present'] as num?;
  final year = '${rc['academic_year']?['label'] ?? AppConfig.academicYearLabel}';
  final title = isTest ? '${(exam?['name'] ?? term).toString().toUpperCase()} · MARKS' : 'PERFORMANCE RECORD';
  final part = (data['participation'] ?? '').toString().trim();
  final coaching = '${data['coaching'] ?? ''}'.trim();
  final stream = '${data['stream'] ?? ''}'.split('·').first.trim().replaceAll('Two-day ', '');
  final gcode = '${en?['section']?['grade']?['code'] ?? ''}', sname = '${en?['section']?['name'] ?? ''}';
  final cls = gno >= 11 ? '$gcode${stream.isEmpty ? '' : '-$stream'} / $sname${coaching.isEmpty ? '' : ' $coaching'}' : _cls(en);
  final mainHasParts = !isTest && groups['main']!.any((p) => partsOf(p).isNotEmpty);
  // One page, always: the marks part shrinks a little when a class has many subjects, and the signatures,
  // grading notes and the check code stay at the bottom of the same page.
  doc.addPage(pw.Page(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 26),
    build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
     pw.Expanded(child: pw.FittedBox(fit: pw.BoxFit.scaleDown, alignment: pw.Alignment.topCenter, child: pw.SizedBox(width: PdfPageFormat.a4.width - 72,
      child: pw.Column(mainAxisSize: pw.MainAxisSize.min, crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
      if (withHeader) _header(k, badge: showCbse) else pw.SizedBox(height: 78),   // pre-printed paper: the top stays empty
      _title(k, title, isTest ? year : '${(exam?['name'] ?? term).toString().toUpperCase()} · $year'),
      _infoBox(k, [
        ('Name', (st['full_name'] as String).toUpperCase()), ('Admission No.', '${st['admission_no'] ?? ''}'),
        ('Class / Section', cls), ('Date of birth', st['dob'] == null ? '' : DateFormat('d MMM yyyy').format(DateTime.parse(st['dob']))),
        ('Father', '${st['father_name'] ?? ''}'), ('Mother', '${st['mother_name'] ?? ''}'),
      ]),
      _section(k, isTest ? 'Scholastic' : 'Part 1 · Scholastic'),
      if (groups['main']!.isEmpty) pw.Text('Marks for this ${isTest ? 'test' : 'exam'} have not been entered yet.', style: const pw.TextStyle(fontSize: 9, color: _muted))
      else if (mainHasParts) partsTable(groups['main']!)
      else table(groups['main']!, withTotal: !isTest),   // periodic tests: marks and grade per subject, no total
      if (groups['r3']!.isNotEmpty) ...[pw.SizedBox(height: 6), _section(k, 'Third language · school-assessed, not in the total'), table(groups['r3']!, withTotal: false, result: true)],
      if (groups['skill']!.isNotEmpty) ...[pw.SizedBox(height: 6), table(groups['skill']!, withTotal: false)],
      if (!isTest) ...[
        pw.SizedBox(height: 6),
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            _section(k, life.isNotEmpty ? 'Part 2A · Arts, sports & GK' : 'Part 2 · Co-scholastic${three ? ' (A – C)' : ' (A – E)'}'),
            if (areas.isEmpty && extra.isEmpty) pw.Text('—', style: const pw.TextStyle(fontSize: 9, color: _muted))
            else pw.Table(columnWidths: const {0: pw.FlexColumnWidth(3), 1: pw.FlexColumnWidth(1)}, children: [
              _headRow(k, ['Area', 'Grade']),
              for (final a in areas) _row(k, [a, coOf(a)]),
              for (final a in extra) _row(k, [a, '${co[a]}']),
            ]),
          ])),
          pw.SizedBox(width: 14),
          pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
            _section(k, 'Attendance & health'),
            pw.Table(columnWidths: const {0: pw.FlexColumnWidth(2), 1: pw.FlexColumnWidth(1.4)}, children: [
              _headRow(k, ['Item', 'Value']),
              _row(k, ['Working days', _fmt(wd)]),
              _row(k, ['Days present', _fmt(dp)]),
              _row(k, ['Attendance', wd == null || dp == null || wd == 0 ? '—' : '${(dp * 100 / wd).round()}%']),
              _row(k, ['Height', rc['height_cm'] == null ? '—' : '${_fmt(rc['height_cm'] as num)} cm']),
              _row(k, ['Weight', rc['weight_kg'] == null ? '—' : '${_fmt(rc['weight_kg'] as num)} kg']),
            ]),
          ])),
        ]),
        if (life.isNotEmpty) ...[
          _section(k, 'Part 2B · Thinking, social and emotional skills'),
          pw.Table(columnWidths: const {0: pw.FlexColumnWidth(6), 1: pw.FlexColumnWidth(1)}, children: [
            _headRow(k, ['Skill', 'Grade']),
            for (final a in life) _row(k, [a, coOf(a)]),
          ]),
        ],
      ],
      if ((rc['remarks'] ?? '').toString().trim().isNotEmpty) ...[_section(k, 'Remarks'), _note(k, '${rc['remarks']}'.trim())],
      if (part.isNotEmpty) ...[_section(k, 'Specific participation'), _note(k, part)],
      ])))),
      pw.SizedBox(height: 26),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        for (final s in ['Class Teacher', 'Principal', 'Parent']) pw.Container(
          width: 130, padding: const pw.EdgeInsets.only(top: 4),
          decoration: const pw.BoxDecoration(border: pw.Border(top: pw.BorderSide(color: _muted, width: .6))),
          child: pw.Text(s, textAlign: pw.TextAlign.center, style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
        ),
      ]),
      pw.SizedBox(height: 10),
      pw.Text('Scholastic grading: ${grades.legend()}', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
      if (mainHasParts) pw.Text('AB: absent for the written paper; the total then shows the internal marks alone.', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
      if (!isTest) pw.Text(three ? 'Co-scholastic (3-point): A Excellent · B Good · C Fair' : 'Co-scholastic (5-point): A Outstanding · B Very good · C Good · D Fair · E Needs improvement', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
      pw.SizedBox(height: 6),
      _verifyFoot(k, verifyUrl('c', rc['id']), [
        'Scan to check this report card on the school’s system.',
        'Issued through Royale Connect${rc['published_at'] == null ? '' : ' on ${_dmy(rc['published_at'])}'}.',
      ]),
    ]),
  ));
}

/// Any list as a printable page with the school's header: registers, the fee day sheet, marks sheets, reminder slips.
Future<Uint8List> buildTablePdf({required String title, String? sub, required List<String> head, required List<List<String>> rows,
    List<double>? flex, bool landscape = false, List<String>? total, String? note, int leftAligned = 1, double size = 8.5}) async {
  final k = await _kit();
  final doc = pw.Document(title: title, author: k.school.name, theme: _theme(k));
  final widths = <int, pw.TableColumnWidth>{for (var i = 0; i < head.length; i++) i: pw.FlexColumnWidth(flex != null && i < flex.length ? flex[i] : (i < leftAligned ? 3 : 1))};
  pw.Widget cell(String t, {bool bold = false, PdfColor? color, required int i}) => pw.Padding(padding: const pw.EdgeInsets.symmetric(horizontal: 3, vertical: 3.2),
      child: pw.Text(t, textAlign: i < leftAligned ? pw.TextAlign.left : pw.TextAlign.center, style: pw.TextStyle(font: bold ? k.bold : k.base, fontSize: size, color: color ?? _ink)));
  doc.addPage(pw.MultiPage(
    pageFormat: landscape ? PdfPageFormat.a4.landscape : PdfPageFormat.a4,
    margin: const pw.EdgeInsets.fromLTRB(28, 26, 28, 24),
    footer: (c) => pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
      pw.Text('Royale Connect · printed ${DateFormat('d MMM yyyy, h:mm a').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 7, color: _muted)),
      pw.Text('Page ${c.pageNumber} of ${c.pagesCount}', style: const pw.TextStyle(fontSize: 7, color: _muted)),
    ]),
    build: (_) => [
      _header(k, contact: false),
      _title(k, title.toUpperCase(), sub ?? ''),
      pw.Table(columnWidths: widths, border: pw.TableBorder.all(color: _line, width: .5), children: [
        pw.TableRow(decoration: const pw.BoxDecoration(color: _crimson), repeat: true,
            children: [for (final (i, h) in head.indexed) cell(h, bold: true, color: PdfColors.white, i: i)]),
        for (final r in rows) pw.TableRow(children: [for (final (i, c) in r.indexed) cell(c, i: i)]),
        if (total != null) pw.TableRow(decoration: const pw.BoxDecoration(color: _goldTint), children: [for (final (i, c) in total.indexed) cell(c, bold: true, i: i)]),
      ]),
      if (note != null) pw.Padding(padding: const pw.EdgeInsets.only(top: 8), child: pw.Text(note, style: const pw.TextStyle(fontSize: 7.5, color: _muted))),
    ],
  ));
  return doc.save();
}

void openTablePdf(BuildContext context, {required String title, String? sub, required List<String> head, required List<List<String>> rows,
    List<double>? flex, bool landscape = false, List<String>? total, String? note, int leftAligned = 1, double size = 8.5}) => Navigator.of(context).push(MaterialPageRoute(
  builder: (_) => PdfDocScreen(title: title, fileName: 'RCIS-${_safe(title)}.pdf',
      make: () => buildTablePdf(title: title, sub: sub, head: head, rows: rows, flex: flex, landscape: landscape, total: total, note: note, leftAligned: leftAligned, size: size)),
));

/// Fee reminder slips, eight to a page, to cut and send home. Each: (student, class, admission no., what is due, amount).
Future<Uint8List> buildFeeSlipsPdf(List<({String student, String cls, String adm, String items, num amount})> slips) async {
  final k = await _kit();
  final doc = pw.Document(title: 'Fee reminder slips', author: k.school.name, theme: _theme(k));
  pw.Widget slip(({String student, String cls, String adm, String items, num amount}) s) => pw.Container(
    padding: const pw.EdgeInsets.all(10), margin: const pw.EdgeInsets.all(4),
    decoration: pw.BoxDecoration(border: pw.Border.all(color: _gold, width: .8), borderRadius: pw.BorderRadius.circular(6)),
    child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
      pw.Text(k.school.name, style: pw.TextStyle(font: k.serif, fontSize: 9.5, color: _crimson)),
      pw.SizedBox(height: 2),
      pw.Text('FEE REMINDER · ${DateFormat('d MMM yyyy').format(DateTime.now())}', style: pw.TextStyle(font: k.bold, fontSize: 7, letterSpacing: 1, color: _muted)),
      pw.SizedBox(height: 6),
      pw.Text(s.student, style: pw.TextStyle(font: k.bold, fontSize: 10.5)),
      pw.Text('${s.cls} · ${s.adm}', style: const pw.TextStyle(fontSize: 8, color: _muted)),
      pw.SizedBox(height: 5),
      pw.Text(s.items, maxLines: 3, style: const pw.TextStyle(fontSize: 8)),
      pw.Spacer(),
      pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
        pw.Text('Amount due', style: const pw.TextStyle(fontSize: 8, color: _muted)),
        pw.Text(k.money(s.amount), style: pw.TextStyle(font: k.bold, fontSize: 11, color: _crimson)),
      ]),
      pw.SizedBox(height: 3),
      pw.Text('Please pay in the Royale Connect app (Fees). If already paid, kindly ignore this slip.', style: const pw.TextStyle(fontSize: 6.8, color: _muted)),
    ]));
  for (var i = 0; i < slips.length; i += 8) {
    final page = slips.skip(i).take(8).toList();
    doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.all(22), build: (_) => pw.Column(children: [
      for (var r = 0; r < 4; r++) pw.Expanded(child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
        for (var c = 0; c < 2; c++) pw.Expanded(child: r * 2 + c < page.length ? slip(page[r * 2 + c]) : pw.SizedBox()),
      ])),
    ])));
  }
  return doc.save();
}

pw.Widget _note(_Kit k, String t) => pw.Container(
  padding: const pw.EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  decoration: pw.BoxDecoration(color: _cream, border: pw.Border.all(color: _creamLine, width: .8), borderRadius: pw.BorderRadius.circular(6)),
  child: pw.Text(t, style: const pw.TextStyle(fontSize: 9.5, lineSpacing: 2)),
);
// ---------------------------------------------------------------- viewer (download · share · print)
class PdfDocScreen extends StatefulWidget {
  final String title, fileName;
  final Future<Uint8List> Function() make;
  const PdfDocScreen({super.key, required this.title, required this.fileName, required this.make});
  @override
  State<PdfDocScreen> createState() => _PdfDocScreenState();
}

class _PdfDocScreenState extends State<PdfDocScreen> {
  late final Future<Uint8List> _doc = widget.make();
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: PdfPreview(
      build: (_) => _doc,
      pdfFileName: widget.fileName,
      canChangePageFormat: false,
      canChangeOrientation: false,
      canDebug: false,
      allowPrinting: true,
      allowSharing: true,
      loadingWidget: const Center(child: CircularProgressIndicator()),
      onError: (context, e) => Center(child: Padding(padding: const EdgeInsets.all(24), child: Text('Could not make the PDF. ${friendlyError(e)}', textAlign: TextAlign.center))),
    ),
  );
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');

void openReceiptPdf(BuildContext context, String paymentId, {String? receiptNo}) => Navigator.of(context).push(MaterialPageRoute(
  builder: (_) => PdfDocScreen(title: 'Fee receipt', fileName: 'RCIS-receipt-${_safe(receiptNo ?? paymentId)}.pdf', make: () => buildReceiptPdf(paymentId)),
));

/// The short version of a report card for the results envelope: each subject with its grade, and the overall grade.
/// Same rules as the PDF (the term's main exam, or the test of that name). Subjects without marks are left out.
Future<({String term, String year, List<(String, String)> grades, String? overall})> reportCardSummary(String reportCardId) async {
  final rc = await db.from('report_card').select('id,academic_year_id,term,academic_year:academic_year_id(label)').eq('id', reportCardId).single();
  final yearId = rc['academic_year_id'] as String;
  final term = rc['term'] as String;
  final year = '${rc['academic_year']?['label'] ?? AppConfig.academicYearLabel}';
  final grades = _Grades(List<Map<String, dynamic>>.from(await db.from('grading_scale').select('min_pct,max_pct,grade_label').eq('academic_year_id', yearId).order('min_pct', ascending: false)));
  final data = Map<String, dynamic>.from(await db.rpc('report_card_data', params: {'rc_id': reportCardId}) as Map);
  final exams = List<Map<String, dynamic>>.from(data['exams'] ?? const []);
  final byName = exams.where((e) => '${e['name']}'.toLowerCase() == term.toLowerCase()).toList();
  final inTerm = exams.where((e) => '${e['term']}'.toLowerCase() == term.toLowerCase()).toList()
    ..sort((a, b) => (b['max_marks'] as num).compareTo(a['max_marks'] as num));
  final exam = byName.isNotEmpty ? byName.first : (inTerm.isEmpty ? null : inTerm.first);
  final maxMarks = (exam?['max_marks'] as num?) ?? 100;
  final out = <(String, String)>[];
  num sum = 0; var counted = 0;
  for (final m in List<Map<String, dynamic>>.from(data['marks'] ?? const [])) {
    if (m['exam_id'] != exam?['id'] || m['absent'] == true) continue;
    final i = m['internal'] as num?, e = m['external'] as num?;
    if (e == null && (byName.isEmpty || i == null)) continue;
    final t = (i ?? 0) + (e ?? 0);
    out.add(('${m['subject'] ?? ''}', grades.of(t * 100 / maxMarks)));
    sum += t; counted++;
  }
  return (term: term, year: year, grades: out, overall: counted == 0 ? null : grades.of(sum * 100 / (counted * maxMarks)));
}

void openReportCardPdf(BuildContext context, String reportCardId, {String? name, bool? header}) {
  db.rpc('report_card_opened', params: {'rc_id': reportCardId}).then((_) {}, onError: (_) {});   // counts only a family's own published card
  Navigator.of(context).push(MaterialPageRoute(
  builder: (_) => PdfDocScreen(title: 'Report card', fileName: 'RCIS-report-card-${_safe(name ?? reportCardId)}.pdf', make: () => buildReportCardPdf(reportCardId, header: header)),
  ));
}

/// The whole class in one file, ready for the printer.
void openReportCardsPdf(BuildContext context, List<String> ids, {required String label, bool? header}) => Navigator.of(context).push(MaterialPageRoute(
  builder: (_) => PdfDocScreen(title: 'Report cards · $label', fileName: 'RCIS-report-cards-${_safe(label)}.pdf', make: () => buildReportCardsPdf(ids, header: header)),
));

// ---------------------------------------------------------------- MONTHLY REPORT (for the Principal / management)
Future<Uint8List> buildMonthlyReportPdf(DateTime month, String highlights) async {
  final k = await _kit();
  final d = Map<String, dynamic>.from(await db.rpc('monthly_report', params: {'p_month': DateFormat('yyyy-MM-dd').format(month)}) as Map);
  int i(String key) => (d[key] as num?)?.toInt() ?? 0;
  String pct(String key) => d[key] == null ? '—' : '${(d[key] as num).round()}%';
  String money0(num n) => '${k.rupee ? '₹' : 'Rs. '}${NumberFormat('#,##,##0', 'en_IN').format(n)}';
  final total = i('families_total'), using = i('families_using');
  pw.Widget head(String t) => pw.Padding(padding: const pw.EdgeInsets.only(top: 14, bottom: 4),
      child: pw.Text(t.toUpperCase(), style: pw.TextStyle(font: k.bold, fontSize: 9, letterSpacing: 1, color: _crimson)));
  pw.Widget row(String a, String b) => pw.Container(
      padding: const pw.EdgeInsets.symmetric(vertical: 5),
      decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _line, width: .6))),
      child: pw.Row(children: [pw.Expanded(child: pw.Text(a, style: pw.TextStyle(font: k.base, fontSize: 10))), pw.Text(b, style: pw.TextStyle(font: k.bold, fontSize: 10))]));
  final events = List<String>.from(d['events'] ?? const []);
  final doc = pw.Document();
  doc.addPage(pw.Page(pageFormat: PdfPageFormat.a4, margin: const pw.EdgeInsets.fromLTRB(36, 30, 36, 30), build: (_) => pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.stretch, children: [
    _header(k),
    pw.SizedBox(height: 10),
    pw.Text('Monthly report · ${d['month']}', style: pw.TextStyle(font: k.serif, fontSize: 17, color: _ink)),
    pw.Text('Prepared by Royale Connect on ${DateFormat('d MMMM yyyy').format(DateTime.now())}', style: const pw.TextStyle(fontSize: 8.5, color: _muted)),
    head('Fees'),
    row('Collected this month', '${money0(d['fees_collected'] ?? 0)} · ${i('receipts')} receipts'),
    row('Still due (overdue today)', '${money0(d['overdue_amount'] ?? 0)} · ${i('overdue_students')} students'),
    head('Families & teachers'),
    row('Families using the app', '$using of $total${total > 0 ? ' (${(using * 100 / total).round()}%)' : ''}'),
    row('Notices sent · read on average', '${i('notices')} · ${pct('notices_read_pct')}'),
    row('Messages from families · answered within 24 hours', '${i('messages_from_families')} · ${pct('answered_24h_pct')}'),
    row('Homework and diary posts by teachers', '${i('homework_posts')}'),
    row('School bus trips tracked live', '${i('bus_trips')}'),
    head('Students'),
    row('New admissions · students who left', '${i('admissions')} · ${i('left')}'),
    row('Parent feedback (appreciations · concerns · all)', '${i('appreciations')} · ${i('concerns')} · ${i('feedback_total')}'),
    if (events.isNotEmpty || highlights.trim().isNotEmpty) ...[
      head('Highlights'),
      if (highlights.trim().isNotEmpty) pw.Text(highlights.trim(), style: pw.TextStyle(font: k.base, fontSize: 10, lineSpacing: 3)),
      if (events.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 4), child: pw.Text('Events: ${events.join(' · ')}', style: pw.TextStyle(font: k.base, fontSize: 10, color: _muted))),
    ],
    pw.Spacer(),
    pw.Text('Private chats between parents and teachers are never read — only counts are shown.', style: const pw.TextStyle(fontSize: 7.5, color: _muted)),
  ])));
  return doc.save();
}

void openMonthlyReport(BuildContext context, DateTime month, String highlights) => Navigator.of(context).push(MaterialPageRoute(
  builder: (_) => PdfDocScreen(title: 'Monthly report', fileName: 'RCIS-monthly-report-${DateFormat('yyyy-MM').format(month)}.pdf', make: () => buildMonthlyReportPdf(month, highlights)),
));
