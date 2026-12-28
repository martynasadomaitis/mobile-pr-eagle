import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/router.dart';
import '../../app/theme.dart';
import '../../app/widgets/action_button.dart';
import '../../app/widgets/load_error.dart';
import '../../app/widgets/text_box.dart';
import '../../app/widgets/toolbar.dart';
import '../../git_providers/account.dart';
import '../../git_providers/providers.dart';
import '../../git_providers/session.dart';

/// Chooses the repositories whose pull requests the app shows. Opens after
/// signing in, and later from the account screen.
class RepositoriesScreen extends ConsumerStatefulWidget {
  const RepositoriesScreen({super.key});

  @override
  ConsumerState<RepositoriesScreen> createState() => _RepositoriesScreenState();
}

class _RepositoriesScreenState extends ConsumerState<RepositoriesScreen> {
  late final _followed = {...?ref.read(sessionProvider).account?.repositories};
  late final _chosen = {..._followed};

  /// Null until the user picks another one.
  String? _workspace;
  String _query = '';
  bool _isSaving = false;

  Future<void> _save(List<String> repositories) async {
    if (_isSaving) return;
    final messenger = ScaffoldMessenger.of(context);
    final router = GoRouter.of(context);
    setState(() => _isSaving = true);
    try {
      await ref.read(sessionProvider.notifier).follow(repositories);
      if (mounted) router.canPop() ? router.pop() : router.go('/');
    } on Object {
      messenger.showSnackBar(
        const SnackBar(content: Text('Your choice could not be saved.')),
      );
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final from = ref.watch(siteConnectionProvider);
    final loadedWorkspaces = ref.watch(workspacesProvider(from));
    final workspaces = loadedWorkspaces.value;
    final followed = ref.watch(
      sessionProvider.select((session) => session.account?.workspace),
    );
    final workspace =
        _workspace ??
        (workspaces == null
            ? null
            : workspaces.contains(followed)
            ? followed
            : workspaces.firstOrNull);
    final ofWorkspace = workspace == null
        ? null
        : repositoriesProvider((from: from, workspace: workspace));
    final loaded = ofWorkspace == null ? null : ref.watch(ofWorkspace);
    final repositories = loaded?.value ?? const <String>[];
    // Others may have been deleted, or belong to another workspace.
    final chosen = repositories.where(_chosen.contains).toList();
    return ToolbarScreen(
      backgroundColor: context.colors.surface,
      toolbar: Toolbar(
        title: 'Repositories to follow',
        actions: [
          if (!Navigator.canPop(context))
            ToolbarButton(
              icon: Icons.account_circle_outlined,
              tooltip: 'Account',
              onPressed: () => context.push(accountPath),
            ),
        ],
      ),
      bottomBar: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: SizedBox(
          width: double.infinity,
          child: ActionButton(
            switch (chosen.length) {
              0 => 'Follow repositories',
              1 => 'Follow 1 repository',
              final count => 'Follow $count repositories',
            },
            isBusy: _isSaving,
            onPressed: chosen.isEmpty ? null : () => unawaited(_save(chosen)),
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.only(top: Toolbar.rowHeight),
          child: Column(
            children: [
              if (workspaces != null && workspaces.length > 1)
                _workspaceChoice(workspaces, workspace),
              if (repositories.isNotEmpty) _search(),
              Expanded(
                child: loadedWorkspaces.hasFailed
                    ? LoadError(
                        error: loadedWorkspaces.error!,
                        onRetry: () => ref.invalidate(workspacesProvider(from)),
                      )
                    : loaded != null && loaded.hasFailed
                    ? LoadError(
                        error: loaded.error!,
                        onRetry: () => ref.invalidate(ofWorkspace!),
                      )
                    : (workspaces?.isEmpty ?? false)
                    ? const _Nothing('This account cannot see any repository.')
                    : loaded?.value == null
                    ? const Center(child: CircularProgressIndicator())
                    : _list(repositories),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _workspaceChoice(List<String> workspaces, String? workspace) =>
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
        child: Row(
          spacing: 12,
          children: [
            Text(
              (ref.watch(sessionProvider).account?.site ?? GitSite.bitbucket)
                  .groupName,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            Expanded(
              child: DropdownButton<String>(
                value: workspace,
                isExpanded: true,
                onChanged: _isSaving
                    ? null
                    : (picked) => setState(() => _workspace = picked),
                items: [
                  for (final each in workspaces)
                    DropdownMenuItem(
                      value: each,
                      child: Text(each, overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            ),
          ],
        ),
      );

  Widget _search() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
    child: TextField(
      onChanged: (query) => setState(() => _query = query.trim().toLowerCase()),
      textInputAction: TextInputAction.search,
      autocorrect: false,
      style: const TextStyle(fontSize: 16),
      decoration: textBox(context, hint: 'Find a repository').copyWith(
        prefixIcon: const Icon(Icons.search, size: 18),
        prefixIconConstraints: const BoxConstraints(minWidth: 36),
      ),
    ),
  );

  Widget _list(List<String> repositories) {
    String nameOf(String repository) => repository.split('/').last;
    final shown = [
      for (final isFollowed in [true, false])
        for (final each in repositories)
          if (_followed.contains(each) == isFollowed &&
              nameOf(each).toLowerCase().contains(_query))
            each,
    ];
    if (shown.isEmpty) {
      return _Nothing(
        repositories.isEmpty
            ? 'You cannot see any repository here.'
            : 'No repositories match.',
      );
    }
    return ListView.builder(
      padding: EdgeInsets.zero,
      itemCount: shown.length,
      itemBuilder: (_, index) {
        final repository = shown[index];
        return CheckboxListTile(
          value: _chosen.contains(repository),
          enabled: !_isSaving,
          onChanged: (isChosen) => setState(
            () => isChosen!
                ? _chosen.add(repository)
                : _chosen.remove(repository),
          ),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          horizontalTitleGap: 4,
          minTileHeight: 40,
          visualDensity: VisualDensity.compact,
          activeColor: context.colors.ink,
          checkColor: context.colors.surface,
          title: Text(nameOf(repository), style: const TextStyle(fontSize: 15)),
        );
      },
    );
  }
}

class _Nothing extends StatelessWidget {
  const _Nothing(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 16, color: context.colors.mutedInk),
      ),
    ),
  );
}
