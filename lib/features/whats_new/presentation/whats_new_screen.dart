import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../design/design.dart';
import '../application/whats_new_controller.dart';
import '../domain/whats_new_entries.dart';

/// Settings → What's new: every entry, newest first. Opening it counts as
/// seeing the newest one.
class WhatsNewScreen extends ConsumerStatefulWidget {
  const WhatsNewScreen({super.key});

  @override
  ConsumerState<WhatsNewScreen> createState() => _WhatsNewScreenState();
}

class _WhatsNewScreenState extends ConsumerState<WhatsNewScreen> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      unawaited(ref.read(whatsNewUnseenProvider.notifier).markSeen());
    });
  }

  @override
  Widget build(BuildContext context) {
    return AppPage(
      title: "What's new",
      subtitle: 'Recent changes to FinRoot',
      padBody: false,
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.screenGutter,
          0,
          AppSpacing.screenGutter,
          AppSpacing.huge,
        ),
        children: [
          for (final e in kWhatsNew) ...[
            const SizedBox(height: AppSpacing.sm),
            AppCard(
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: WhatsNewEntryView(e),
            ),
          ],
        ],
      ),
    );
  }
}

/// One entry: version and date, then its points.
class WhatsNewEntryView extends StatelessWidget {
  const WhatsNewEntryView(this.entry, {super.key, this.showHeading = true});

  final WhatsNewEntry entry;
  final bool showHeading;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showHeading) ...[
          Text(
            'FinRoot ${entry.version}',
            style: AppTypography.bodyStrong.copyWith(color: palette.ink),
          ),
          Text(
            entry.date,
            style: AppTypography.label.copyWith(color: palette.muted),
          ),
          const SizedBox(height: AppSpacing.md),
        ],
        for (final p in entry.points)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpacing.sm),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 7, right: AppSpacing.sm),
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: palette.accent,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    p,
                    style: AppTypography.body.copyWith(color: palette.ink),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// The sheet shown once after an update: "What's new in FinRoot {version}",
/// the newest entry's points and "Got it", which stores it as seen.
Future<void> showWhatsNewSheet(BuildContext context, WidgetRef ref) {
  final entry = kWhatsNew.first;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheetContext) {
      final palette = sheetContext.palette;
      return SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
          AppSpacing.xl,
        ),
        child: Column(
          key: const ValueKey('whats-new-sheet'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              "What's new in FinRoot ${entry.version}",
              style: AppTypography.display.copyWith(
                color: palette.ink,
                fontSize: 22,
                height: 28 / 22,
              ),
            ),
            const SizedBox(height: AppSpacing.lg),
            WhatsNewEntryView(entry, showHeading: false),
            const SizedBox(height: AppSpacing.lg),
            FilledButton(
              key: const ValueKey('whats-new-got-it'),
              onPressed: () async {
                await ref.read(whatsNewUnseenProvider.notifier).markSeen();
                if (sheetContext.mounted) Navigator.of(sheetContext).pop();
              },
              child: const Text('Got it'),
            ),
          ],
        ),
      );
    },
  );
}

/// Wraps the signed-in app shell: on first build, shows the What's new sheet
/// when this device hasn't seen the newest entry. Renders [child] unchanged.
class WhatsNewPrompt extends ConsumerStatefulWidget {
  const WhatsNewPrompt({super.key, required this.child});
  final Widget child;

  @override
  ConsumerState<WhatsNewPrompt> createState() => _WhatsNewPromptState();
}

class _WhatsNewPromptState extends ConsumerState<WhatsNewPrompt> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (ref.read(whatsNewUnseenProvider)) {
        unawaited(showWhatsNewSheet(context, ref));
      }
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The small unread dot on the way into Settings, while the newest entry is
/// unseen.
class WhatsNewDot extends ConsumerWidget {
  const WhatsNewDot({super.key, this.size = 9});
  final double size;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(whatsNewUnseenProvider)) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('whats-new-dot'),
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: context.finance.expense,
        shape: BoxShape.circle,
      ),
    );
  }
}
