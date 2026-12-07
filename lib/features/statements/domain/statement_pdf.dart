// Lays a Statement out as an A4 PDF. Pure and repeatable: the same statement
// and labels give the same bytes, in both apps (web: src/lib/statements/statementPdf.ts).

import 'dart:typed_data';

import 'pdf_writer.dart';
import 'statement_ledger.dart';

class StatementHeader {
  const StatementHeader({
    required this.accountName,
    required this.madeOn,
    this.accountDetail,
    this.holder,
  });

  factory StatementHeader.fromJson(Map<String, dynamic> json) =>
      StatementHeader(
        accountName: json['accountName'] as String,
        madeOn: json['madeOn'] as String,
        accountDetail: json['accountDetail'] as String?,
        holder: json['holder'] as String?,
      );

  final String accountName;

  /// e.g. "HDFC Bank · Savings · ••4321". Optional.
  final String? accountDetail;

  /// Whose statement: the person's or the workspace's name. Optional.
  final String? holder;

  /// yyyy-mm-dd, printed as "Made on".
  final String madeOn;
}

const List<String> _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

/// "2025-04-01" → "1 Apr 2025".
String dayText(String iso) {
  final parts = (iso.length > 10 ? iso.substring(0, 10) : iso)
      .split('-')
      .map(int.parse)
      .toList();
  return '${parts[2]} ${_months[parts[1] - 1]} ${parts[0]}';
}

/// Indian grouping with two decimals: 123456.5 → "1,23,456.50"; negatives get "-".
String moneyText(double v) {
  final neg = v < 0;
  final x = v.abs() * 100;
  final f = x.floorToDouble();
  final cents = (x - f >= 0.5 ? f + 1 : f).toInt(); // Math.round
  final whole = cents ~/ 100;
  final frac = '${cents % 100}'.padLeft(2, '0');
  var s = '$whole';
  if (s.length > 3) {
    final last3 = s.substring(s.length - 3);
    var rest = s.substring(0, s.length - 3);
    final groups = <String>[];
    while (rest.length > 2) {
      groups.insert(0, rest.substring(rest.length - 2));
      rest = rest.substring(0, rest.length - 2);
    }
    if (rest.isNotEmpty) groups.insert(0, rest);
    s = '${groups.join(',')},$last3';
  }
  return '${neg ? '-' : ''}$s.$frac';
}

const Rgb _ink = (0.11, 0.13, 0.16);
const Rgb _muted = (0.42, 0.45, 0.5);
const Rgb _band = (0.95, 0.96, 0.97);
const Rgb _green = (0.05, 0.5, 0.3);

const double _m = 40; // margin
const double _row = 16;
// Columns: date, description, category, money out, money in, balance (right edges for numbers).
const double _colDate = _m;
const double _colDesc = _m + 62;
const double _colCat = _m + 232;
const double _colOutR = _m + 375;
const double _colInR = _m + 445;
const double _colBalR = A4.width - _m;

void _tableHead(PdfPage p, double y) {
  p.box(_m, y - 11, A4.width - 2 * _m, 16, _band);
  void head(double x, String label, [PdfAlign align = PdfAlign.left]) => p.text(
    x,
    y,
    label,
    size: 8,
    font: PdfFont.bold,
    color: _muted,
    align: align,
  );
  head(_colDate + 4, 'Date');
  head(_colDesc, 'Description');
  head(_colCat, 'Category');
  head(_colOutR, 'Money out', PdfAlign.right);
  head(_colInR, 'Money in', PdfAlign.right);
  head(_colBalR - 4, 'Balance', PdfAlign.right);
}

/// The statement as PDF bytes.
Uint8List statementPdf(Statement s, StatementHeader h) {
  final pages = <PdfPage>[];
  var p = PdfPage();
  pages.add(p);

  // Header.
  p.text(
    _m,
    52,
    'Account statement',
    size: 18,
    font: PdfFont.bold,
    color: _ink,
  );
  p.text(
    _m,
    72,
    fitText(h.accountName, 300, 11, PdfFont.bold),
    size: 11,
    font: PdfFont.bold,
    color: _ink,
  );
  final detail = h.accountDetail;
  if (detail != null && detail.isNotEmpty) {
    p.text(_m, 87, fitText(detail, 300, 9), color: _muted);
  }
  final holder = h.holder;
  if (holder != null && holder.isNotEmpty) {
    p.text(
      A4.width - _m,
      52,
      fitText(holder, 200, 10, PdfFont.bold),
      size: 10,
      font: PdfFont.bold,
      color: _ink,
      align: PdfAlign.right,
    );
  }
  p.text(
    A4.width - _m,
    72,
    '${dayText(s.from)} to ${dayText(s.to)}',
    color: _ink,
    align: PdfAlign.right,
  );
  p.text(
    A4.width - _m,
    87,
    'Made on ${dayText(h.madeOn)}',
    color: _muted,
    align: PdfAlign.right,
  );
  p.line(_m, 100, A4.width - _m, 100);

  // Summary.
  final boxes = <(String, double)>[
    ('Opening balance', s.opening),
    ('Money in', s.moneyIn),
    ('Money out', s.moneyOut),
    ('Closing balance', s.closing),
  ];
  const bw = (A4.width - 2 * _m - 30) / 4;
  for (var i = 0; i < boxes.length; i++) {
    final (label, v) = boxes[i];
    final x = _m + i * (bw + 10);
    p.box(x, 112, bw, 40, _band);
    p.text(x + 8, 126, label, size: 8, color: _muted);
    p.text(
      x + 8,
      143,
      'Rs ${moneyText(v)}',
      size: 11,
      font: PdfFont.bold,
      color: i == 1 ? _green : _ink,
    );
  }

  double y = 180;
  _tableHead(p, y);
  y += _row + 2;
  const bottom = A4.height - 60;
  if (s.rows.isEmpty) {
    p.text(_m + 4, y, 'No payments in this period.', color: _muted);
  }
  for (final r in s.rows) {
    if (y > bottom) {
      p = PdfPage();
      pages.add(p);
      y = 52;
      _tableHead(p, y);
      y += _row + 2;
    }
    p.text(_colDate + 4, y, dayText(r.date), size: 8.5, color: _ink);
    p.text(
      _colDesc,
      y,
      fitText(r.description, _colCat - _colDesc - 8, 8.5),
      size: 8.5,
      color: _ink,
    );
    p.text(
      _colCat,
      y,
      fitText(r.category, _colOutR - 62 - _colCat, 8.5),
      size: 8.5,
      color: _muted,
    );
    if (r.moneyOut != 0 && !r.moneyOut.isNaN) {
      p.text(
        _colOutR,
        y,
        moneyText(r.moneyOut),
        size: 8.5,
        color: _ink,
        align: PdfAlign.right,
      );
    }
    if (r.moneyIn != 0 && !r.moneyIn.isNaN) {
      p.text(
        _colInR,
        y,
        moneyText(r.moneyIn),
        size: 8.5,
        color: _green,
        align: PdfAlign.right,
      );
    }
    p.text(
      _colBalR - 4,
      y,
      moneyText(r.balance),
      size: 8.5,
      color: _ink,
      align: PdfAlign.right,
    );
    p.line(_m, y + 5, A4.width - _m, y + 5, width: 0.3, color: (0.9, 0.9, 0.9));
    y += _row;
  }

  // Footer on every page.
  for (var i = 0; i < pages.length; i++) {
    final pg = pages[i];
    pg.text(
      _m,
      A4.height - 30,
      'Made by FinRoot from your own records. It is not a statement issued by a bank.',
      size: 7.5,
      color: _muted,
    );
    pg.text(
      A4.width - _m,
      A4.height - 30,
      'Page ${i + 1} of ${pages.length}',
      size: 7.5,
      color: _muted,
      align: PdfAlign.right,
    );
  }

  return writePdf(pages, '${h.accountName} statement ${s.from} to ${s.to}');
}
