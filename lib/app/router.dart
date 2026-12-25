import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../features/code_viewer/file_viewer_screen.dart';
import '../features/pull_request_list/pull_request_list_screen.dart';
import '../features/pull_request_overview/pull_request_screen.dart';

/// Such as `/pull-requests/acme-pay/billing-api/482`.
String pullRequestPath(PullRequestId id) =>
    '/pull-requests/${id.repository}/${id.number}';

/// Of a changed file, such as `/pull-requests/…/482/file?path=src%2Fmain.ts`.
String filePath(PullRequestId id, String path) => Uri(
  path: '${pullRequestPath(id)}/file',
  queryParameters: {'path': path},
).toString();

PullRequestId _idFrom(GoRouterState state) {
  final path = state.pathParameters;
  return (
    repository: '${path['workspace']}/${path['repository']}',
    number: int.parse(path['number']!),
  );
}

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
        builder: (context, state) => PullRequestScreen(_idFrom(state)),
        routes: [
          GoRoute(
            path: 'file',
            builder: (context, state) => FileViewerScreen(
              _idFrom(state),
              path: state.uri.queryParameters['path'] ?? '',
            ),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
