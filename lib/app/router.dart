import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../features/code_viewer/file_viewer_screen.dart';
import '../features/edit_pull_request/edit_screen.dart';
import '../features/pull_request_list/pull_request_list_screen.dart';
import '../features/pull_request_overview/pull_request_screen.dart';
import '../features/review_actions/merge_screen.dart';

/// Such as `/pull-requests/acme-pay/billing-api/482`.
String pullRequestPath(PullRequestId id) =>
    '/pull-requests/${id.repository}/${id.number}';

/// Of a changed file, such as `/pull-requests/…/482/file?path=src%2Fmain.ts`.
/// Opens it at a comment [thread] if there is one.
String filePath(PullRequestId id, String path, {String? thread}) => Uri(
  path: '${pullRequestPath(id)}/file',
  queryParameters: {'path': path, 'thread': ?thread},
).toString();

String mergePath(PullRequestId id) => '${pullRequestPath(id)}/merge';
String editPath(PullRequestId id) => '${pullRequestPath(id)}/edit';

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
            builder: (context, state) {
              final query = state.uri.queryParameters;
              return FileViewerScreen(
                _idFrom(state),
                path: query['path'] ?? '',
                thread: query['thread'],
              );
            },
          ),
          GoRoute(
            path: 'merge',
            builder: (context, state) => MergeScreen(_idFrom(state)),
          ),
          GoRoute(
            path: 'edit',
            builder: (context, state) => EditScreen(_idFrom(state)),
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
