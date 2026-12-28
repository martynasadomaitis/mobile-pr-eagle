import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/theme.dart';
import '../../app/widgets/ask.dart';
import '../../app/widgets/avatar.dart';
import '../../core/models.dart';
import '../../git_providers/account.dart';
import '../../git_providers/session.dart';

/// The accounts that are not in use. Tapping one switches to it.
class OtherAccounts extends ConsumerWidget {
  const OtherAccounts({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final others = ref
        .watch(sessionProvider.select((session) => session.accounts))
        .others;
    if (others.isEmpty) return const SizedBox();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Other accounts',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        for (final account in others)
          Row(
            children: [
              Expanded(
                child: MergeSemantics(
                  child: Semantics(
                    button: true,
                    hint: 'Switches to this account',
                    child: InkWell(
                      onTap: () {
                        final router = GoRouter.of(context);
                        ref
                            .read(sessionProvider.notifier)
                            .switchTo(account.personId);
                        // The list, unless the account needs something first.
                        router.go('/');
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 7),
                        child: AccountRow(account, avatarSize: 32),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.logout, size: 20),
                color: context.colors.mutedInk,
                tooltip: 'Sign out ${account.login}',
                onPressed: () => unawaited(askToSignOut(context, account)),
              ),
            ],
          ),
      ],
    );
  }
}

/// Who an account belongs to, and where it works.
class AccountRow extends StatelessWidget {
  const AccountRow(this.account, {super.key, required this.avatarSize});

  final Account account;
  final double avatarSize;

  @override
  Widget build(BuildContext context) {
    final muted = TextStyle(fontSize: 14, color: context.colors.mutedInk);
    return Row(
      spacing: 12,
      children: [
        AccountAvatar(account, size: avatarSize),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 2,
            children: [
              Text(
                account.name,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(account.login, style: muted),
              Text(
                [account.site.label, ?account.workspace].join(' / '),
                style: muted,
              ),
              if (account.token.isEmpty)
                Text(
                  'Needs a new token',
                  style: muted.copyWith(color: context.colors.attention),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Shows the initials, unlike the avatar of "You" beside comments.
class AccountAvatar extends StatelessWidget {
  const AccountAvatar(this.account, {super.key, required this.size});

  final Account account;
  final double size;

  @override
  Widget build(BuildContext context) => Avatar(
    Person(id: account.personId, name: account.name),
    size: size,
  );
}

Future<void> askToSignOut(BuildContext context, Account account) async {
  final messenger = ScaffoldMessenger.of(context);
  // Signing out can close the screen.
  final router = GoRouter.of(context);
  final container = ProviderScope.containerOf(context, listen: false);
  final signsOut = await ask(
    context,
    title: 'Sign out ${account.login}?',
    text:
        'This deletes the token, the followed repositories and any unsent texts '
        'of this account from this phone. You need a token to sign in again.',
    no: 'Stay signed in',
    yes: 'Sign out',
  );
  if (!(signsOut ?? false)) return;
  final isInUse =
      container.read(sessionProvider).account?.personId == account.personId;
  try {
    await container.read(sessionProvider.notifier).signOut(account.personId);
    // The list of the next one, or signing in.
    if (isInUse) router.go('/');
  } on Object {
    messenger.showSnackBar(
      const SnackBar(content: Text('The token could not be deleted.')),
    );
  }
}
