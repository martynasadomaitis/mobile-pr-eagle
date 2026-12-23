import 'package:flutter/material.dart';

/// Placeholder until the list is built on the demo provider (plan step 3).
class PullRequestListScreen extends StatelessWidget {
  const PullRequestListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Pull requests')),
      body: const Center(child: Text('No pull requests yet')),
    );
  }
}
