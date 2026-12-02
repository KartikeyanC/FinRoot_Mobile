import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../design/design.dart';
import '../privacy/income_privacy.dart' show UnlockResult;
import 'app_lock.dart';
import 'app_lock_screen.dart';

/// Asks for proof it is the owner: the FinRoot PIN when the app lock uses one,
/// else the phone's own lock (fingerprint, face or screen lock), whether or
/// not the app lock is on. True once proved.
Future<bool> confirmItsYou(BuildContext context, WidgetRef ref) async {
  if (ref.read(appLockProvider).mode == AppLockMode.pin) {
    return await showModalBottomSheet<bool>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => const _PinSheet(),
        ) ??
        false;
  }
  final messenger = ScaffoldMessenger.of(context);
  final r = await ref
      .read(appLockProvider.notifier)
      .confirmWithDevice('Confirm it\'s you');
  final msg = switch (r) {
    UnlockResult.ok => null,
    UnlockResult.failed => 'Not confirmed.',
    UnlockResult.noLock =>
      'Set a screen lock (fingerprint or PIN) on this phone first.',
  };
  if (msg != null) {
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }
  return r == UnlockResult.ok;
}

class _PinSheet extends ConsumerStatefulWidget {
  const _PinSheet();

  @override
  ConsumerState<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends ConsumerState<_PinSheet> {
  String _entered = '';
  String? _message;
  bool _busy = false;

  void _press(String digit) {
    final len = ref.read(appLockProvider).pinLength;
    if (_busy || _entered.length >= len) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() {
      _entered += digit;
      _message = null;
    });
    if (_entered.length == len) unawaited(_submit());
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    final r = await ref.read(appLockProvider.notifier).submitPin(_entered);
    if (!mounted) return;
    if (r == PinCheck.ok) {
      Navigator.of(context).pop(true);
      return;
    }
    final left = maxPinAttempts - ref.read(appLockProvider).failedAttempts;
    unawaited(HapticFeedback.heavyImpact());
    setState(() {
      _busy = false;
      _entered = '';
      _message = r == PinCheck.waiting
          ? 'Too many wrong tries. Try again in a little while.'
          : 'Wrong PIN. $left ${left == 1 ? 'try' : 'tries'} left.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.xl,
          0,
          AppSpacing.xl,
          AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Enter your FinRoot PIN',
              style: AppTypography.title.copyWith(color: palette.ink),
            ),
            const SizedBox(height: AppSpacing.xl),
            PinDots(
              length: ref.watch(appLockProvider).pinLength,
              filled: _entered.length,
            ),
            const SizedBox(height: AppSpacing.md),
            Semantics(
              liveRegion: true,
              child: Text(
                _message ?? '',
                key: const Key('confirm-pin-message'),
                textAlign: TextAlign.center,
                style: AppTypography.body.copyWith(
                  color: context.finance.danger,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: PinKeypad(
                enabled: !_busy,
                onDigit: _press,
                onBackspace: () {
                  if (_entered.isEmpty) return;
                  setState(
                    () => _entered = _entered.substring(0, _entered.length - 1),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
