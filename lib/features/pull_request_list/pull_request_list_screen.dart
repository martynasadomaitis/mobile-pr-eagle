import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Placeholder until the list is built on the demo provider (plan step 3).
class PullRequestListScreen extends StatelessWidget {
  const PullRequestListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pull requests')),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text('No pull requests yet'),
            if (!kReleaseMode)
              TextButton(
                onPressed: () => context.push('/prototype/code'),
                child: const Text('Open the code viewer prototype'),
              ),
          ],
        ),
      ),
    );
  }
}
