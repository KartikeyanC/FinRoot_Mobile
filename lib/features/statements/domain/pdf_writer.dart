// A very small PDF writer: A4 pages, Helvetica and Helvetica-Bold (the fonts
// every PDF reader has built in), text, lines and filled boxes. Enough for a
// statement, without a PDF library. The output is the same bytes for the same
// drawing, in both apps (the web's copy is src/lib/statements/pdfWriter.ts).

import 'dart:typed_data';

/// A4 in points.
abstract final class A4 {
  static const double width = 595.28;
  static const double height = 841.89;
}

enum PdfFont { regular, bold }

/// A colour as red, green, blue, each 0–1.
typedef Rgb = (double, double, double);

// Advance widths (1/1000 em) for characters 32–126, from the standard Adobe metrics.
const List<int> _helvetica = [
  278, 278, 355, 556, 556, 889, 667, 191, 333, 333, 389, 584, 278, 333, 278, //
  278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 278, 278, 584, 584,
  584, 556, 1015, 667, 667, 722, 722, 667, 611, 778, 722, 278, 500, 667, 556,
  833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 278,
  278, 278, 469, 556, 333, 556, 556, 500, 556, 556, 278, 556, 556, 222, 222,
  500, 222, 833, 556, 556, 556, 556, 333, 500, 278, 556, 500, 722, 500, 500,
  500, 334, 260, 334, 584,
];
const List<int> _helveticaBold = [
  278, 333, 474, 556, 556, 889, 722, 238, 333, 333, 389, 584, 278, 333, 278, //
  278, 556, 556, 556, 556, 556, 556, 556, 556, 556, 556, 333, 333, 584, 584,
  584, 611, 975, 722, 722, 722, 722, 667, 611, 778, 722, 278, 556, 722, 611,
  833, 722, 778, 667, 778, 722, 667, 611, 722, 667, 944, 667, 667, 611, 333,
  278, 333, 584, 556, 333, 556, 611, 556, 611, 556, 333, 611, 611, 278, 278,
  556, 278, 889, 611, 611, 611, 611, 389, 556, 333, 611, 556, 778, 556, 556,
  500, 389, 280, 389, 584,
];

// The web runs `normalize("NFKD")` and then drops combining marks
// (U+0300–U+036F). Dart has no Unicode normaliser built in, so the letters of
// Latin-1 Supplement and Latin Extended-A (U+00C0–U+017F) are mapped here to
// what NFKD + stripping gives (generated from Node's normalize, one character
// per code point, from U+00C0). Letters with no decomposition (Æ, Ø, ß, Ł, …)
// map to themselves and so print as "?", as on the web. The few that NFKD
// turns into two characters are in [_latinPairs].
//
// Limit: precomposed letters outside U+00C0–U+017F (Vietnamese, Latin
// Extended-B/Additional, full-width forms, ligatures such as "ﬁ") are not
// decomposed and print as "?", where the web would print the base letters.
const String _latinBase =
    'AAAAAAÆCEEEEIIIIÐNOOOOO×ØUUUUYÞßaaaaaaæceeeeiiiiðnooooo÷øuuuuyþy'
    'AaAaAaCcCcCcCcDdĐđEeEeEeEeEeGgGgGgGgHhĦħIiIiIiIiIıĲĳJjKkĸLlLlLlĿŀŁł'
    'NnNnNnŉŊŋOoOoOoŒœRrRrRrSsSsSsSsTtTtŦŧUuUuUuUuUuUuWwYyYZzZzZzs';
const Map<int, String> _latinPairs = {
  0x132: 'IJ',
  0x133: 'ij',
  0x13F: 'L·',
  0x140: 'l·',
  0x149: 'ʼn',
};

/// NFKD then combining marks dropped, for the letters [_latinBase] covers.
String _stripAccents(String s) {
  final out = StringBuffer();
  for (final c in s.runes) {
    if (c >= 0x300 && c <= 0x36F) continue;
    if (c >= 0xC0 && c <= 0x17F) {
      out.write(_latinPairs[c] ?? _latinBase[c - 0xC0]);
    } else {
      out.writeCharCode(c);
    }
  }
  return out.toString();
}

final _rupee = RegExp('₹\\s?');
final _singleQuotes = RegExp('[‘’]');
final _doubleQuotes = RegExp('[“”]');
final _dashes = RegExp('[–—]');
final _middleDot = RegExp('·');
final _bullets = RegExp('[•●]');
final _oddSpaces = RegExp('[   ]');
final _breaks = RegExp(r'[\r\n\t]+');

/// Text the built-in fonts can draw: printable ASCII only. "₹" becomes "Rs ",
/// "·" becomes "-", "•" becomes "*", accents are dropped, curly quotes and
/// dashes become plain ones, anything else becomes "?" (one "?" per code
/// point, so an emoji is one "?").
String pdfSafe(String text) {
  var s = text
      .replaceAll(_rupee, 'Rs ')
      .replaceAll(_singleQuotes, "'")
      .replaceAll(_doubleQuotes, '"')
      .replaceAll(_dashes, '-')
      .replaceAll('…', '...')
      .replaceAll(_middleDot, '-')
      .replaceAll(_bullets, '*')
      .replaceAll(_oddSpaces, ' ');
  s = _stripAccents(s).replaceAll(_breaks, ' ');
  final out = StringBuffer();
  for (final c in s.runes) {
    out.write(c >= 32 && c <= 126 ? String.fromCharCode(c) : '?');
  }
  return out.toString();
}

/// Width of [text] (already pdfSafe) in points.
double textWidth(String text, double size, [PdfFont font = PdfFont.regular]) {
  final table = font == PdfFont.bold ? _helveticaBold : _helvetica;
  var w = 0;
  for (final c in text.codeUnits) {
    w += c >= 32 && c <= 126 ? table[c - 32] : 556;
  }
  return (w * size) / 1000;
}

/// [text] cut to fit [width], with "..." when it was cut.
String fitText(
  String text,
  double width,
  double size, [
  PdfFont font = PdfFont.regular,
]) {
  final t = pdfSafe(text);
  if (textWidth(t, size, font) <= width) return t;
  var lo = 0;
  var hi = t.length;
  while (lo < hi) {
    final mid = (lo + hi + 1) ~/ 2;
    if (textWidth('${t.substring(0, mid).trimRight()}...', size, font) <=
        width) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  return '${t.substring(0, lo).trimRight()}...';
}

/// A number for the content stream: at most 2 decimals, no trailing zeros,
/// printed as JavaScript's `String(n)` prints it (12 not 12.0, -0 as 0).
String _n(double v) {
  final x = v * 100;
  final f = x.floorToDouble();
  final r = (x - f >= 0.5 ? f + 1 : f) / 100; // Math.round: halves go up
  if (r == 0) return '0';
  if (r == r.truncateToDouble() && r.abs() < 1e21) return r.toInt().toString();
  return r.toString();
}

String _escape(String t) =>
    t.replaceAll(r'\', r'\\').replaceAll('(', r'\(').replaceAll(')', r'\)');

String _colour(Rgb c) => '${_n(c.$1)} ${_n(c.$2)} ${_n(c.$3)}';

enum PdfAlign { left, right }

/// One page's drawing. y is measured from the top of the page.
class PdfPage {
  final List<String> ops = [];

  void text(
    double x,
    double y,
    String text, {
    double size = 9,
    PdfFont font = PdfFont.regular,
    Rgb color = (0, 0, 0),
    PdfAlign align = PdfAlign.left,
  }) {
    final t = pdfSafe(text);
    final left = align == PdfAlign.right ? x - textWidth(t, size, font) : x;
    ops.add(
      'BT /${font == PdfFont.bold ? 'F2' : 'F1'} ${_n(size)} Tf ${_colour(color)} rg '
      '${_n(left)} ${_n(A4.height - y)} Td (${_escape(t)}) Tj ET',
    );
  }

  void line(
    double x1,
    double y1,
    double x2,
    double y2, {
    double width = 0.5,
    Rgb color = (0.8, 0.8, 0.8),
  }) {
    ops.add(
      '${_n(width)} w ${_colour(color)} RG ${_n(x1)} ${_n(A4.height - y1)} m '
      '${_n(x2)} ${_n(A4.height - y2)} l S',
    );
  }

  void box(double x, double y, double w, double h, Rgb fill) {
    ops.add(
      '${_colour(fill)} rg ${_n(x)} ${_n(A4.height - y - h)} ${_n(w)} ${_n(h)} re f',
    );
  }
}

/// Builds the file. [title] goes in the document info; no dates, so output is repeatable.
Uint8List writePdf(List<PdfPage> pages, String title) {
  // 1 catalog, 2 pages, 3 F1, 4 F2, 5 info, then a page and its content per page.
  const first = 6;
  final pageIds = [for (var i = 0; i < pages.length; i++) first + i * 2];
  final objects = List<String>.filled(first + pages.length * 2, '');
  objects[1] = '<< /Type /Catalog /Pages 2 0 R >>';
  objects[2] =
      '<< /Type /Pages /Kids [${pageIds.map((id) => '$id 0 R').join(' ')}] /Count ${pages.length} >>';
  objects[3] = '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>';
  objects[4] = '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>';
  objects[5] = '<< /Title (${_escape(pdfSafe(title))}) /Producer (FinRoot) >>';
  for (var i = 0; i < pages.length; i++) {
    final id = pageIds[i];
    final stream = pages[i].ops.join('\n');
    objects[id] =
        '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ${_n(A4.width)} ${_n(A4.height)}] '
        '/Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> /Contents ${id + 1} 0 R >>';
    objects[id + 1] =
        '<< /Length ${stream.length} >>\nstream\n$stream\nendstream';
  }

  final out = StringBuffer('%PDF-1.4\n');
  final offsets = List<int>.filled(objects.length, 0);
  for (var id = 1; id < objects.length; id++) {
    offsets[id] = out.length;
    out.write('$id 0 obj\n${objects[id]}\nendobj\n');
  }
  final xref = out.length;
  out.write('xref\n0 ${objects.length}\n0000000000 65535 f \n');
  for (var id = 1; id < objects.length; id++) {
    out.write('${'${offsets[id]}'.padLeft(10, '0')} 00000 n \n');
  }
  out.write(
    'trailer\n<< /Size ${objects.length} /Root 1 0 R /Info 5 0 R >>\n'
    'startxref\n$xref\n%%EOF\n',
  );
  // Everything is ASCII, so one byte per character.
  return Uint8List.fromList(out.toString().codeUnits);
}
