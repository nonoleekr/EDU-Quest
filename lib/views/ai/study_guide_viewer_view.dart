import 'package:flutter/material.dart';

import '../../models/study_guide.dart';
import '../../theme/pixel_theme.dart';
import '../../widgets/navigation_shell.dart';
import '../../widgets/pixel/pixel_badge.dart';
import '../../widgets/pixel/pixel_button.dart';
import '../../widgets/pixel/pixel_panel.dart';
import '../../widgets/pixel/pixel_responsive.dart';
import '../../widgets/pixel/pixel_sprites.dart';

String studyProviderBadgeLabel(String providerMode) {
  switch (providerMode) {
    case StudyProviderMode.freePlan:
      return 'Free Plan AI';
    case StudyProviderMode.byokGemini:
      return 'Gemini BYOK';
    case StudyProviderMode.byokOpenRouter:
      return 'OpenRouter BYOK';
    case StudyProviderMode.notebooklmImport:
    default:
      return 'NotebookLM';
  }
}

/// 16-bit "Study Tome" reader for reviewing a teacher's published companion
/// study guide (pre-quiz briefing) or a student's local solo-practice tome.
class StudyGuideViewerView extends StatelessWidget {
  const StudyGuideViewerView({
    super.key,
    required this.guide,
    this.onStartSoloPractice,
  });

  final StudyGuide guide;
  final VoidCallback? onStartSoloPractice;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    final canPractice =
        guide.isLocalOnly && guide.practiceQuestions.isNotEmpty && onStartSoloPractice != null;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            const PixelSpriteIcon(PixelSprite.tome, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Study Tome',
                overflow: TextOverflow.ellipsis,
                style: PixelTheme.displayStyle(16, color: tokens.onPrimary),
              ),
            ),
          ],
        ),
        actions: const [PixelHudActions()],
      ),
      body: PixelResponsiveContainer(
        maxWidth: 820,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            PixelPanel(
              color: tokens.surface,
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: tokens.surfaceAlt,
                          border: Border.all(color: tokens.border, width: 2),
                        ),
                        child: const PixelSpriteIcon(PixelSprite.tome, size: 32),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              guide.title,
                              style: PixelTheme.displayStyle(18, color: tokens.primary),
                            ),
                            if (guide.sourceLabel.trim().isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Source: ${guide.sourceLabel}',
                                style: PixelTheme.bodyStyle(13, color: tokens.mutedInk),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      PixelBadge(
                        compact: true,
                        color: tokens.surfaceAlt,
                        textColor: tokens.ink,
                        leading: const PixelSpriteIcon(PixelSprite.spark, size: 14),
                        label: studyProviderBadgeLabel(guide.providerMode),
                      ),
                      PixelBadge(
                        compact: true,
                        color: guide.isLocalOnly
                            ? tokens.gold
                            : (guide.isPublished ? tokens.success : tokens.surfaceAlt),
                        textColor: guide.isLocalOnly
                            ? tokens.onGold
                            : (guide.isPublished ? Colors.white : tokens.ink),
                        label: guide.isLocalOnly
                            ? 'Local Solo Tome'
                            : (guide.isPublished ? 'Published Guide' : 'Draft Guide'),
                      ),
                      if (guide.notes.isNotEmpty)
                        PixelBadge(
                          compact: true,
                          color: tokens.surfaceAlt,
                          textColor: tokens.ink,
                          label:
                              '${guide.notes.length} ${guide.notes.length == 1 ? 'Note' : 'Notes'}',
                        ),
                    ],
                  ),
                  if (canPractice) ...[
                    const SizedBox(height: 16),
                    PixelButton(
                      key: const Key('tome_start_practice_button'),
                      label: 'Practice Quiz (${guide.practiceQuestions.length} Qs)',
                      variant: PixelButtonVariant.gold,
                      icon: const PixelSpriteIcon(PixelSprite.scroll, size: 18),
                      onPressed: onStartSoloPractice,
                    ),
                  ],
                ],
              ),
            ),
            if (guide.summaryMd.trim().isNotEmpty) ...[
              const SizedBox(height: 18),
              Text(
                'Summary',
                style: PixelTheme.displayStyle(15, color: tokens.ink),
              ),
              const SizedBox(height: 8),
              PixelPanel(
                color: tokens.surface,
                padding: const EdgeInsets.all(16),
                child: Text(
                  guide.summaryMd,
                  style: PixelTheme.bodyStyle(15, color: tokens.ink, height: 1.55),
                ),
              ),
            ],
            if (guide.notes.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'Key Study Notes',
                style: PixelTheme.displayStyle(15, color: tokens.ink),
              ),
              const SizedBox(height: 10),
              for (var i = 0; i < guide.notes.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _StudyNoteCard(index: i + 1, note: guide.notes[i]),
                ),
            ],
            if (guide.citations.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Source Citations',
                style: PixelTheme.displayStyle(15, color: tokens.ink),
              ),
              const SizedBox(height: 8),
              PixelPanel(
                color: tokens.surfaceAlt,
                shadowOffset: const Offset(2, 2),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < guide.citations.length; i++) ...[
                      if (i > 0) const Divider(height: 18),
                      Text(
                        guide.citations[i].label,
                        style: PixelTheme.displayStyle(11, color: tokens.primary),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '"${guide.citations[i].quote}"',
                        style: PixelTheme.bodyStyle(13, color: tokens.ink, height: 1.45),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            if (guide.summaryMd.trim().isEmpty && guide.notes.isEmpty) ...[
              const SizedBox(height: 20),
              const PixelStateBanner(
                icon: PixelSpriteIcon(PixelSprite.tome, size: 44),
                title: 'No Study Notes Yet',
                message: 'This tome currently has no summary or study notes.',
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _StudyNoteCard extends StatelessWidget {
  const _StudyNoteCard({required this.index, required this.note});

  final int index;
  final StudyNote note;

  @override
  Widget build(BuildContext context) {
    final tokens = context.pixel;
    return PixelPanel(
      color: tokens.surface,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 28,
                height: 28,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: tokens.gold,
                  border: Border.all(color: tokens.border, width: 2),
                ),
                child: Text(
                  '$index',
                  style: PixelTheme.displayStyle(12, color: tokens.onGold),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  note.heading.isNotEmpty ? note.heading : 'Key Point $index',
                  style: PixelTheme.displayStyle(14, color: tokens.ink),
                ),
              ),
            ],
          ),
          if (note.body.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              note.body,
              style: PixelTheme.bodyStyle(14, color: tokens.ink, height: 1.5),
            ),
          ],
          if (note.sourceQuote != null && note.sourceQuote!.isNotEmpty) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: tokens.surfaceAlt,
                border: Border(
                  left: BorderSide(color: tokens.primary, width: 4),
                  top: BorderSide(color: tokens.border.withValues(alpha: 0.4), width: 1),
                  right: BorderSide(color: tokens.border.withValues(alpha: 0.4), width: 1),
                  bottom: BorderSide(color: tokens.border.withValues(alpha: 0.4), width: 1),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Source Quote',
                    style: PixelTheme.displayStyle(10, color: tokens.primary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '"${note.sourceQuote!}"',
                    style: PixelTheme.bodyStyle(13, color: tokens.mutedInk, height: 1.4),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
