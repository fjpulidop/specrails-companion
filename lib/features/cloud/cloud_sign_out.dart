import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization.dart';
import '../../core/theme.dart';
import '../../data/cloud/cloud_providers.dart';
import 'cloud_words.dart';

/// Signs out after saying what that does. True when nothing is left on the phone.
/// What did not work is told wherever the person is by then.
Future<bool> confirmCloudSignOut(BuildContext context, WidgetRef ref) async {
  const title = 'Sign out of the cloud?';
  const body = 'Everything that came from the cloud is erased from this phone. Your projects stay on your computers and in the cloud. To come back, sign in again and compare the letters with a computer.';
  final bool? sure;
  if (isApple(context)) {
    sure = await showCupertinoModalPopup<bool>(
      context: context,
      builder: (ctx) => CupertinoActionSheet(
        title: const AppText(title),
        message: const AppText(body),
        actions: [CupertinoActionSheetAction(key: const ValueKey('cloud-sign-out-yes'), isDestructiveAction: true, onPressed: () => Navigator.pop(ctx, true), child: const AppText('Sign out'))],
        cancelButton: CupertinoActionSheetAction(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
      ),
    );
  } else {
    sure = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const AppText(title),
        content: const AppText(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const AppText('Cancel')),
          TextButton(key: const ValueKey('cloud-sign-out-yes'), onPressed: () => Navigator.pop(ctx, true), child: AppText('Sign out', style: TextStyle(color: ctx.colors.danger))),
        ],
      ),
    );
  }
  if (sure != true || !context.mounted) return false;
  // Being out takes this screen away, and the words with it.
  final messenger = ScaffoldMessenger.of(context), words = {for (final problem in const ['not_signed_out', 'not_told']) problem: cloudErrorText(context, problem: problem)!};
  final problem = await ref.read(cloudProvider.notifier).signOut();
  if (problem != null && messenger.mounted) messenger.showSnackBar(SnackBar(content: Text(words[problem]!), persist: false, duration: const Duration(seconds: 12)));
  return problem != 'not_signed_out';
}
