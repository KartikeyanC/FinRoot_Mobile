import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../design/design.dart';
import '../../billing/presentation/billing_screen.dart';
import '../application/ask_providers.dart';
import '../domain/ask_chat.dart';
import 'ask_chart_view.dart';

/// R8 (0.1.51), Fold parity #54: Ask FinRoot (web Ask.tsx). Questions about
/// your own money, answered by Claude through the read-only tools of the AI
/// connector, with a chart when one helps. Paid plans only, with a monthly
/// cap; the conversation stays on this device.
class AskScreen extends ConsumerStatefulWidget {
  const AskScreen({super.key});

  static const route = '/ask';

  @override
  ConsumerState<AskScreen> createState() => _AskScreenState();
}

class _AskScreenState extends ConsumerState<AskScreen> {
  final _draft = TextEditingController();
  final _scroll = ScrollController();

  @override
  void dispose() {
    _draft.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _send(String text) {
    if (text.trim().isEmpty || ref.read(askControllerProvider).busy) return;
    ref.read(askControllerProvider.notifier).ask(text);
    _draft.clear();
    _toEnd();
  }

  void _toEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final available = ref.watch(askAvailableProvider);
    final s = ref.watch(askControllerProvider);
    final quota = s.quota ?? ref.watch(askQuotaProvider).value;
    final palette = context.palette;
    ref.listen(askControllerProvider, (a, b) {
      if ((a?.entries.length ?? 0) != b.entries.length || a?.busy != b.busy) _toEnd();
    });

    Widget body;
    if (available.isLoading) {
      body = const LoadingView();
    } else if (available.value != true) {
      body = const EmptyView(
        icon: Icons.construction_outlined,
        title: "Ask FinRoot isn't switched on yet",
        message: 'It needs a server update. Everything else works as before.',
      );
    } else if ((quota?.cap == 0) || s.errorCode == 'plan') {
      body = EmptyView(
        icon: Icons.auto_awesome_outlined,
        title: 'Ask FinRoot comes with a paid plan',
        message:
            'Ask about your spending, budgets, accounts and investments, and get answers with charts.',
        action: FilledButton(
          onPressed: () => context.push(BillingScreen.route),
          child: const Text('See plans'),
        ),
      );
    } else {
      body = Column(
        children: [
          Expanded(
            child: ListView(
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenGutter,
                AppSpacing.sm,
                AppSpacing.screenGutter,
                AppSpacing.lg,
              ),
              children: [
                if (s.entries.isEmpty)
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Try one of these',
                          style: AppTypography.bodyStrong.copyWith(color: palette.ink),
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        Wrap(
                          spacing: AppSpacing.sm,
                          runSpacing: AppSpacing.sm,
                          children: [
                            for (final q in kAskSuggestions)
                              ActionChip(label: Text(q), onPressed: () => _send(q)),
                          ],
                        ),
                      ],
                    ),
                  ),
                for (final e in s.entries) _Bubble(entry: e),
                if (s.busy)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                    child: Row(
                      children: [
                        const SizedBox.square(
                          dimension: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Text(
                          'Looking at your figures…',
                          style: AppTypography.body.copyWith(color: palette.muted),
                        ),
                      ],
                    ),
                  ),
                if (s.error != null)
                  Semantics(
                    liveRegion: true,
                    child: Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: Text(
                        s.error!,
                        style: AppTypography.body.copyWith(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.screenGutter,
                AppSpacing.xs,
                AppSpacing.screenGutter,
                AppSpacing.sm,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _draft,
                          minLines: 1,
                          maxLines: 4,
                          maxLength: kAskMaxChars,
                          textInputAction: TextInputAction.send,
                          onSubmitted: _send,
                          decoration: const InputDecoration(
                            hintText: 'How much did I spend on food this month?',
                            counterText: '',
                          ),
                        ),
                      ),
                      const SizedBox(width: AppSpacing.sm),
                      IconButton.filled(
                        tooltip: 'Ask',
                        onPressed: s.busy ? null : () => _send(_draft.text),
                        icon: const Icon(Icons.send_outlined),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSpacing.xs),
                  Text(
                    'Your question and the figures it needs are sent to Claude '
                    '(Anthropic) to write the answer. The conversation is kept '
                    'only on this phone. Not financial advice.',
                    style: AppTypography.caption.copyWith(color: palette.muted),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    final used = quotaText(quota);
    return AppPage(
      title: 'Ask FinRoot',
      subtitle: used ?? 'Ask about your own money',
      padBody: false,
      actions: [
        if (s.entries.isNotEmpty)
          IconButton(
            tooltip: 'Clear',
            onPressed: () => ref.read(askControllerProvider.notifier).clear(),
            icon: const Icon(Icons.delete_outline),
          ),
      ],
      body: body,
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.entry});

  final AskEntry entry;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final mine = entry.fromMe;
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(top: AppSpacing.md),
        padding: const EdgeInsets.all(AppSpacing.md),
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.88,
        ),
        decoration: BoxDecoration(
          color: mine ? palette.accent : palette.card,
          borderRadius: BorderRadius.circular(18),
          border: mine ? null : Border.all(color: palette.line),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final b in entry.blocks)
              if (b.chart != null)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: AskChartView(chart: b.chart!),
                )
              else
                SelectableText(
                  b.text!,
                  style: AppTypography.body.copyWith(
                    color: mine ? palette.accentText : palette.ink,
                  ),
                ),
          ],
        ),
      ),
    );
  }
}
