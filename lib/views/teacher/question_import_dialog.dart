import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';

import '../../models/question.dart';
import '../../services/question_transfer_service.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/pixel/pixel_button.dart';

/// Lets a teacher paste or choose a question bank and preview it before saving.
/// Pops `true` once the questions are saved.
class QuestionImportDialog extends StatefulWidget {
  const QuestionImportDialog({super.key, required this.existing, required this.onImport});

  final List<Question> existing;
  final Future<void> Function(List<Question> questions) onImport;

  @override
  State<QuestionImportDialog> createState() => _QuestionImportDialogState();
}

class _QuestionImportDialogState extends State<QuestionImportDialog> {
  static const _maxFileBytes = 2 * 1024 * 1024;

  final _controller = TextEditingController();
  QuestionImport? _preview;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _read(String text) {
    setState(() {
      _preview = null;
      _error = null;
      if (text.trim().isEmpty) return;
      try {
        _preview = QuestionTransferService.parse(text, existing: widget.existing);
      } on FormatException catch (e) {
        _error = e.message;
      }
    });
  }

  Future<void> _chooseFile() async {
    try {
      final file = await openFile(acceptedTypeGroups: const [
        XTypeGroup(
          label: 'Question banks',
          extensions: ['csv', 'json'],
          mimeTypes: ['text/csv', 'text/comma-separated-values', 'application/json'],
          uniformTypeIdentifiers: ['public.comma-separated-values-text', 'public.json'],
        ),
      ]);
      if (file == null) return;
      if (await file.length() > _maxFileBytes) {
        if (mounted) setState(() => _error = 'Choose a file smaller than 2 MB.');
        return;
      }
      final text = QuestionTransferService.decode(await file.readAsBytes());
      if (!mounted) return;
      _controller.text = text;
      _read(text);
    } catch (_) {
      if (mounted) setState(() => _error = 'The file could not be opened. Try pasting its contents.');
    }
  }

  Future<void> _import() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onImport(_preview!.questions);
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = 'The questions could not be saved. Nothing was imported. Try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final preview = _preview;
    final ready = preview?.questions.length ?? 0;
    final skipped = preview?.problems.length ?? 0;

    // Leaving while saving would skip the refresh of the question list.
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text('Import questions', style: PixelTheme.displayStyle(16, color: tokens.ink)),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Choose a CSV or JSON file, or paste rows from a spreadsheet. '
                  'The first row must name the columns: ${QuestionTransferService.csvHeader}. '
                  'Correct is a letter from A to D.',
                  style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                ),
                const SizedBox(height: 12),
                PixelButton(
                  label: 'Choose file',
                  variant: PixelButtonVariant.outline,
                  onPressed: _saving ? null : _chooseFile,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('import-text'),
                  controller: _controller,
                  enabled: !_saving,
                  minLines: 4,
                  maxLines: 8,
                  onChanged: _read,
                  style: PixelTheme.bodyStyle(13, color: tokens.ink),
                  decoration: const InputDecoration(labelText: 'Questions'),
                ),
                if (preview != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      '$ready ${ready == 1 ? 'question' : 'questions'} ready'
                      '${skipped > 0 ? ', $skipped skipped' : ''}',
                      style: PixelTheme.bodyStyle(14, color: tokens.ink, weight: FontWeight.w700),
                    ),
                  ),
                  for (final problem in preview.problems.take(10))
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(problem, style: PixelTheme.bodyStyle(12, color: tokens.danger)),
                    ),
                  if (skipped > 10)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'and ${skipped - 10} more',
                        style: PixelTheme.bodyStyle(12, color: tokens.danger),
                      ),
                    ),
                  for (final (index, question) in preview.questions.indexed)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '${index + 1}. ${question.text}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: PixelTheme.bodyStyle(12, color: tokens.ink),
                      ),
                    ),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      _error!,
                      style: PixelTheme.bodyStyle(13, color: tokens.danger, weight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          PixelButton(
            label: 'Cancel',
            compact: true,
            variant: PixelButtonVariant.outline,
            onPressed: _saving ? null : () => Navigator.pop(context),
          ),
          PixelButton(
            label: ready > 0 ? 'Import $ready' : 'Import',
            compact: true,
            isLoading: _saving,
            onPressed: ready > 0 ? _import : null,
          ),
        ],
      ),
    );
  }
}
