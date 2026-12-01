import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../../core/providers/providers.dart';
import '../../../../design/design.dart';
import '../../../privacy/income_privacy.dart';
import '../../../profile/profile_providers.dart';
import '../../../sync/application/sync_status.dart';
import '../../../sync/presentation/sync_status_widgets.dart';
import '../../../workspace/application/workspace_providers.dart';
import '../../../workspace/domain/membership.dart';
import '../../../workspace/presentation/workspace_switcher_sheet.dart';
import '../../domain/greeting.dart';

/// The top of Home (redesign, 1 Dec 2026): the workspace as a round avatar,
/// the greeting and date in one quiet line, the person's name as the heading,
/// and the income-privacy eye. The workspace used to be a pill that showed
/// "The K…" on most phones; its name is the avatar's label now, and tapping it
/// switches workspace when there is more than one. Sync only speaks up when
/// something has not synced: "Up to date" on every visit was noise.
class HomeGreeting extends ConsumerWidget {
  const HomeGreeting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final palette = context.palette;

    final profile = ref.watch(profileProvider).value;
    final email = ref.watch(currentUserProvider)?.email;
    final name = _firstName(profile?.displayName) ?? _localPart(email);
    final workspace = ref.watch(currentMembershipProvider)?.name;
    final count = (ref.watch(membershipsProvider).value ?? const <Membership>[])
        .where((m) => m.isUsable)
        .length;
    final synced = ref.watch(syncStatusProvider).tone == SyncTone.synced;
    final now = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (workspace != null) ...[
              _WorkspaceAvatar(
                name: workspace,
                onTap: count > 1 ? () => showWorkspaceSwitcher(context) : null,
              ),
              const SizedBox(width: AppSpacing.md),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${timeGreeting(now)} · '
                    '${DateFormat('EEE d MMM').format(now)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTypography.body.copyWith(color: palette.muted),
                  ),
                  Semantics(
                    header: true,
                    child: Text(
                      name ?? 'Welcome back',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.title.copyWith(
                        color: palette.ink,
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            const IncomePrivacyButton(),
          ],
        ),
        if (!synced) ...[
          const SizedBox(height: AppSpacing.md),
          const SyncStatusChip(),
        ],
      ],
    );
  }

  String? _firstName(String? displayName) {
    final trimmed = displayName?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    return trimmed.split(RegExp(r'\s+')).first;
  }

  String? _localPart(String? email) {
    if (email == null || !email.contains('@')) return null;
    return email.split('@').first;
  }
}

class _WorkspaceAvatar extends StatelessWidget {
  const _WorkspaceAvatar({required this.name, required this.onTap});

  final String name;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Semantics(
      button: onTap != null,
      label: onTap == null ? 'Workspace $name' : 'Workspace $name, switch',
      excludeSemantics: true,
      child: Tooltip(
        message: name,
        child: Material(
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Ink(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: palette.gradient,
              ),
              child: Stack(
                children: [
                  Center(
                    child: Text(
                      initial,
                      style: AppTypography.title.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Container(
                        width: 18,
                        height: 18,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: palette.card,
                          border: Border.all(color: palette.page, width: 2),
                        ),
                        child: Icon(
                          Icons.unfold_more_rounded,
                          size: 12,
                          color: palette.ink,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
