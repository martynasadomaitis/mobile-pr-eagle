import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../features/code_viewer/prototype/code_viewer_prototype_screen.dart';
import '../features/pull_request_list/pull_request_list_screen.dart';
import '../features/pull_request_overview/pull_request_screen.dart';

/// Such as `/pull-requests/acme-pay/billing-api/482`.
String pullRequestPath(PullRequestId id) =>
    '/pull-requests/${id.repository}/${id.number}';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const PullRequestListScreen(),
      ),
      GoRoute(
        path: '/pull-requests/:workspace/:repository/:number',
        redirect: (context, state) =>
            int.tryParse(state.pathParameters['number']!) == null ? '/' : null,
        builder: (context, state) {
          final path = state.pathParameters;
          return PullRequestScreen((
            repository: '${path['workspace']}/${path['repository']}',
            number: int.parse(path['number']!),
          ));
        },
      ),
      if (!kReleaseMode)
        GoRoute(
          path: '/prototype/code',
          builder: (context, state) => const CodeViewerPrototypeScreen(),
        ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
