import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../git_providers/demo/demo_git_provider.dart';
import '../../git_providers/git_provider.dart';
import '../../git_providers/providers.dart';

/// Lets a developer try slow, failing and empty responses.
Future<void> showDemoMenu(BuildContext context, DemoGitProvider provider) =>
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _DemoMenu(provider),
    );

class _DemoMenu extends ConsumerStatefulWidget {
  const _DemoMenu(this.provider);

  final DemoGitProvider provider;

  @override
  ConsumerState<_DemoMenu> createState() => _DemoMenuState();
}

class _DemoMenuState extends ConsumerState<_DemoMenu> {
  static const _fast = Duration(milliseconds: 400);
  static const _slow = Duration(seconds: 3);

  @override
  Widget build(BuildContext context) {
    final provider = widget.provider;
    return SafeArea(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SwitchListTile(
              title: const Text('Slow responses'),
              value: provider.delay == _slow,
              onChanged: (slow) =>
                  setState(() => provider.delay = slow ? _slow : _fast),
            ),
            SwitchListTile(
              title: const Text('No pull requests'),
              value: provider.isEmpty,
              onChanged: (empty) {
                setState(() => provider.isEmpty = empty);
                ref.invalidate(pullRequestsProvider);
              },
            ),
            ListTile(
              title: const Text('Next request fails'),
              trailing: DropdownButton<GitFailure?>(
                value: provider.nextFailure,
                onChanged: (failure) =>
                    setState(() => provider.nextFailure = failure),
                items: [
                  const DropdownMenuItem(child: Text('No')),
                  for (final failure in GitFailure.values)
                    DropdownMenuItem(value: failure, child: Text(failure.name)),
                ],
              ),
            ),
            if (!kReleaseMode)
              ListTile(
                title: const Text('Code viewer prototype'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(context);
                  GoRouter.of(context).push('/prototype/code');
                },
              ),
          ],
        ),
      ),
    );
  }
}
