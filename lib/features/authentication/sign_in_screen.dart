import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../app/theme.dart';
import '../../app/widgets/action_button.dart';
import '../../app/widgets/dark_header.dart';
import '../../app/widgets/eagle.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/text_box.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/session.dart';
import 'other_accounts.dart';

/// Signs in to Bitbucket with an API token that the user created there.
class SignInScreen extends ConsumerStatefulWidget {
  const SignInScreen({super.key, this.isAdding = false});

  /// Whether somebody is signed in already, and stays so.
  final bool isAdding;

  @override
  ConsumerState<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends ConsumerState<SignInScreen> {
  late final _email = TextEditingController(
    text: widget.isAdding ? null : ref.read(sessionProvider).account?.email,
  );
  final _token = TextEditingController();
  late final _fields = Listenable.merge([_email, _token]);
  bool _isSigningIn = false;
  Object? _error;

  static final _tokenPage = Uri.parse(
    'https://id.atlassian.com/manage-profile/security/api-tokens',
  );

  static const _permissions = {
    'read:user:bitbucket': 'to know who you are',
    'read:workspace:bitbucket': 'to list your workspaces',
    'read:repository:bitbucket': 'to show code',
    'read:pullrequest:bitbucket': 'to show pull requests and comments',
    'write:pullrequest:bitbucket': 'to comment, approve and merge',
  };

  @override
  void dispose() {
    _email.dispose();
    _token.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (_isSigningIn) return;
    setState(() {
      _isSigningIn = true;
      _error = null;
    });
    // Signing in can close this screen.
    final router = GoRouter.of(context);
    final session = ref.read(sessionProvider.notifier);
    try {
      final account = await session.check(
        email: _email.text.trim(),
        // Pasting can add a line break.
        token: _token.text.replaceAll(RegExp(r'\s'), ''),
      );
      // The user has gone back or chosen another account meanwhile.
      if (!mounted) return;
      await session.signIn(account);
      if (widget.isAdding) router.go('/');
    } on Object catch (error) {
      if (mounted) {
        setState(
          () => _error =
              error is GitException && error.failure == GitFailure.signedOut
              ? const GitException(
                  GitFailure.signedOut,
                  'Bitbucket did not accept this email and token.',
                )
              : error,
        );
      }
    } finally {
      if (mounted) setState(() => _isSigningIn = false);
    }
  }

  Future<void> _openTokenPage() async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (await launchUrl(_tokenPage, mode: LaunchMode.externalApplication)) {
        return;
      }
    } on Exception {
      // Told to the user below.
    }
    messenger.showSnackBar(
      SnackBar(content: Text('Open ${_tokenPage.host} in your browser.')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasExpired =
        !widget.isAdding &&
        ref.watch(sessionProvider.select((session) => session.account != null));
    return Scaffold(
      backgroundColor: context.colors.surface,
      body: ListView(
        padding: EdgeInsets.zero,
        children: [
          DarkHeader(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Row(
                spacing: 10,
                children: [
                  if (widget.isAdding)
                    IconButton(
                      icon: const Icon(Icons.arrow_back),
                      color: AppColors.onBar,
                      tooltip: 'Back',
                      onPressed: () => Navigator.maybePop(context),
                    )
                  else
                    const Eagle(size: 28),
                  Expanded(
                    child: Text(
                      widget.isAdding
                          ? 'Add a Bitbucket account'
                          : 'Sign in to Bitbucket',
                      style: const TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (hasExpired) ...[
                    Text(
                      'Your API token has expired or was revoked. Sign in '
                      'with a new one to continue.',
                      style: TextStyle(
                        fontSize: 15,
                        height: 1.4,
                        fontWeight: FontWeight.w600,
                        color: context.colors.attention,
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  ..._form(),
                  const SizedBox(height: 28),
                  if (hasExpired &&
                      ref.watch(
                            sessionProvider.select(
                              (it) => it.accounts.all.length,
                            ),
                          ) >
                          1) ...[
                    const OtherAccounts(),
                    const SizedBox(height: 28),
                  ],
                  ..._help(),
                  if (!kReleaseMode && !widget.isAdding) ...[
                    const SizedBox(height: 16),
                    TextButton(
                      style: TextButton.styleFrom(
                        foregroundColor: context.colors.mutedInk,
                      ),
                      onPressed: ref.read(sessionProvider.notifier).useDemo,
                      child: const Text('Use demo data'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _form() => [
    AutofillGroup(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 14,
        children: [
          LabeledField(
            'Atlassian email',
            field: TextField(
              controller: _email,
              enabled: !_isSigningIn,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              autofillHints: const [AutofillHints.email],
              style: const TextStyle(fontSize: 16),
              decoration: textBox(context),
            ),
          ),
          LabeledField(
            'API token',
            field: TextField(
              controller: _token,
              enabled: !_isSigningIn,
              obscureText: true,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onSubmitted: (_) => _isFilled ? unawaited(_signIn()) : null,
              style: const TextStyle(fontSize: 16),
              decoration: textBox(context),
            ),
          ),
        ],
      ),
    ),
    const SizedBox(height: 14),
    if (_error case final error?) ...[
      ErrorText(error),
      const SizedBox(height: 14),
    ],
    ListenableBuilder(
      listenable: _fields,
      builder: (_, _) => ActionButton(
        'Sign in',
        isBusy: _isSigningIn,
        onPressed: _isFilled ? _signIn : null,
      ),
    ),
    const SizedBox(height: 10),
    Text(
      'The token is kept encrypted on this phone and is sent only to '
      'Bitbucket.',
      style: TextStyle(
        fontSize: 13,
        height: 1.4,
        color: context.colors.mutedInk,
      ),
    ),
  ];

  bool get _isFilled =>
      _email.text.trim().isNotEmpty && _token.text.trim().isNotEmpty;

  List<Widget> _help() {
    const text = TextStyle(fontSize: 15, height: 1.45);
    return [
      const Text(
        'How to get a token',
        style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      for (final (index, step) in const [
        'Open the API tokens of your Atlassian account.',
        'Choose “Create API token with scopes”, and then Bitbucket.',
        'Select these permissions:',
      ].indexed)
        Text('${index + 1}. $step', style: text),
      const SizedBox(height: 6),
      for (final MapEntry(key: name, value: reason) in _permissions.entries)
        Padding(
          padding: const EdgeInsets.only(left: 18, bottom: 6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Can be copied into the search field of Atlassian's page.
              SelectableText(
                name,
                style: const TextStyle(
                  fontFamily: AppFonts.code,
                  fontFeatures: AppFonts.codeFeatures,
                  fontSize: 13,
                ),
              ),
              Text(
                reason,
                style: TextStyle(fontSize: 13, color: context.colors.mutedInk),
              ),
            ],
          ),
        ),
      const SizedBox(height: 8),
      ActionButton(
        'Open Atlassian API tokens',
        isFilled: false,
        color: context.colors.link,
        onPressed: _openTokenPage,
      ),
    ];
  }
}
