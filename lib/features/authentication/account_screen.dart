import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/action_button.dart';
import '../../app/widgets/ask.dart';
import '../../app/widgets/avatar.dart';
import '../../app/widgets/toolbar.dart';
import '../../core/models.dart';
import '../../git_providers/account.dart';
import '../../git_providers/session.dart';
import '../comments/comments.dart';
import '../review_actions/review_actions.dart';

/// Who is signed in and what they follow, with ways to change both.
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
              _person(context, account),
              if (account.repositories.isNotEmpty) ...[
                const SizedBox(height: 22),
                ..._repositories(context, account),
              ],
              const SizedBox(height: 28),
              ActionButton(
                'Sign out',
                isFilled: false,
                color: context.colors.removed,
                onPressed: () => unawaited(_signOut(context)),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _person(BuildContext context, Account account) => Row(
    spacing: 12,
    children: [
      Avatar(
        Person(id: account.personId, name: account.name, isMe: true),
        size: 44,
      ),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 2,
          children: [
            Text(
              account.name,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
            ),
            Text(
              account.email,
              style: TextStyle(fontSize: 14, color: context.colors.mutedInk),
            ),
          ],
        ),
      ),
    ],
  );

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

  Future<void> _signOut(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    // Signing out closes this screen.
    final container = ProviderScope.containerOf(context, listen: false);
    final signsOut = await ask(
      context,
      title: 'Sign out?',
      text:
          'This deletes your API token and the repositories you follow from '
          'this phone. You need a token to sign in again.',
      no: 'Stay signed in',
      yes: 'Sign out',
    );
    if (!(signsOut ?? false) || !context.mounted) return;
    try {
      await container.read(sessionProvider.notifier).signOut();
      container
        ..invalidate(draftsProvider)
        ..invalidate(pendingCommentsProvider)
        ..invalidate(declineReasonProvider);
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Your token could not be deleted.')),
      );
    }
  }
}
