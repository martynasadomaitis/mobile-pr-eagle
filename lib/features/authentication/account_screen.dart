import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/action_button.dart';
import '../../app/widgets/toolbar.dart';
import '../../git_providers/account.dart';
import '../../git_providers/session.dart';
import 'other_accounts.dart';

/// Who is signed in and what they follow, with ways to change both and to use
/// another account.
class AccountScreen extends ConsumerWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Session(:account, :isDemo) = ref.watch(sessionProvider);
    return ToolbarScreen(
      backgroundColor: context.colors.surface,
      toolbar: const Toolbar(title: 'Account'),
      child: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            20,
            Toolbar.rowHeight + 18,
            20,
            24,
          ),
          children: [
            if (isDemo) ...[
              const Text(
                'You are looking at demo data. Nothing is sent to Bitbucket.',
                style: TextStyle(fontSize: 16, height: 1.4),
              ),
              const SizedBox(height: 20),
              ActionButton(
                'Leave the demo',
                onPressed: ref.read(sessionProvider.notifier).leaveDemo,
              ),
            ] else if (account != null) ...[
              AccountRow(account, avatarSize: 44),
              const SizedBox(height: 20),
              const OtherAccounts(),
              const SizedBox(height: 8),
              ActionButton(
                'Add an account',
                isFilled: false,
                color: context.colors.link,
                onPressed: () => unawaited(context.push(addAccountPath)),
              ),
              const SizedBox(height: 24),
              if (account.repositories.isNotEmpty) ...[
                ..._repositories(context, account),
                const SizedBox(height: 24),
              ],
              ActionButton(
                'Sign out',
                isFilled: false,
                color: context.colors.removed,
                onPressed: () => unawaited(askToSignOut(context, account)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _repositories(BuildContext context, Account account) => [
    Row(
      children: [
        Expanded(
          child: Text(
            'Repositories in ${account.workspace}',
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
        ),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.colors.link),
          onPressed: () => context.push(repositoriesPath),
          child: const Text('Change'),
        ),
      ],
    ),
    for (final repository in account.repositories)
      Padding(
        padding: const EdgeInsets.only(bottom: 5),
        child: Text(
          repository.split('/').last,
          style: const TextStyle(fontSize: 15),
        ),
      ),
  ];
}
