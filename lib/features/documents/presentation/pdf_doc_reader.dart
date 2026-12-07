import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../../import/data/pdf_text_reader.dart';
import '../../import/domain/pdf_statement.dart';

/// A picked file: its name and bytes.
typedef PickedFile = ({String name, List<int> bytes});

/// Picks one file with one of [extensions]. Overridden in tests.
final documentPickerProvider =
    Provider<
      Future<PickedFile?> Function(List<String> extensions, String title)
    >(
      (ref) => (extensions, title) async {
        final f = await FilePicker.pickFile(
          type: FileType.custom,
          allowedExtensions: extensions,
          dialogTitle: title,
        );
        if (f == null) return null;
        return (name: f.name, bytes: await f.xFile.readAsBytes());
      },
      name: 'documentPicker',
    );

/// Reads a PDF's words. The PDFium reader the import screen uses; overridden
/// in tests.
final documentPdfReaderProvider = Provider<PdfWordReader>(
  (ref) => readPdfWords,
  name: 'documentPdfReader',
);

/// What reading a PDF's lines gave.
sealed class PdfLinesResult {
  const PdfLinesResult();
}

/// The lines of text, top to bottom (empty for a scan with no text).
class PdfLinesRead extends PdfLinesResult {
  const PdfLinesRead(this.lines);
  final List<String> lines;
}

/// The person cancelled the password.
class PdfLinesCancelled extends PdfLinesResult {
  const PdfLinesCancelled();
}

/// Not a PDF, or damaged.
class PdfLinesUnreadable extends PdfLinesResult {
  const PdfLinesUnreadable();
}

/// A PDF's lines of text, read on the phone (nothing is uploaded), each line's
/// words joined by spaces as the web's `readPdfLineText` does. Asks for the
/// password when the PDF has one; [passwordHint] says what it usually is.
Future<PdfLinesResult> readPdfDocumentLines(
  BuildContext context,
  WidgetRef ref,
  PickedFile file, {
  required String passwordHint,
}) async {
  final read = ref.read(documentPdfReaderProvider);
  String? password;
  while (true) {
    try {
      final words = await read(file.bytes, password: password);
      return PdfLinesRead([for (final l in pdfLines(words)) l.toString()]);
    } on PdfReadException catch (e) {
      switch (e.problem) {
        case PdfReadProblem.needsPassword:
        case PdfReadProblem.wrongPassword:
          if (!context.mounted) return const PdfLinesCancelled();
          password = await showDialog<String>(
            context: context,
            builder: (_) => DocumentPasswordDialog(
              name: file.name,
              wrong: e.problem == PdfReadProblem.wrongPassword,
              hint: passwordHint,
            ),
          );
          if (password == null) return const PdfLinesCancelled();
        case PdfReadProblem.noText:
          return const PdfLinesRead([]);
        case PdfReadProblem.unreadable:
          return const PdfLinesUnreadable();
      }
    }
  }
}

/// Asks for a protected document's password; pops it, or null on Cancel.
/// The same wording as the import screen's, with a hint for this document.
class DocumentPasswordDialog extends StatefulWidget {
  const DocumentPasswordDialog({
    super.key,
    required this.name,
    required this.wrong,
    required this.hint,
  });
  final String name;
  final bool wrong;
  final String hint;

  @override
  State<DocumentPasswordDialog> createState() => _DocumentPasswordDialogState();
}

class _DocumentPasswordDialogState extends State<DocumentPasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final p = _controller.text;
    if (p.isNotEmpty) Navigator.of(context).pop(p);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Password-protected PDF'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            widget.wrong
                ? 'That password didn\'t open ${widget.name}. Check it and '
                      'try again.'
                : '${widget.name} needs a password. ${widget.hint}',
          ),
          const SizedBox(height: AppSpacing.md),
          TextField(
            key: const ValueKey('document-pdf-password'),
            controller: _controller,
            autofocus: true,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: 'PDF password',
              errorText: widget.wrong ? 'Wrong password' : null,
            ),
            onSubmitted: (_) => _submit(),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'Used only to open the file on this phone. It isn\'t saved.',
            style: AppTypography.label.copyWith(color: context.palette.muted),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        TextButton(
          key: const ValueKey('document-pdf-password-open'),
          onPressed: _submit,
          child: const Text('Open'),
        ),
      ],
    );
  }
}
