import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/models.dart';
import '../features/authentication/account_screen.dart';
import '../features/authentication/repositories_screen.dart';
import '../features/authentication/sign_in_screen.dart';
import '../features/code_viewer/file_viewer_screen.dart';
import '../features/edit_pull_request/edit_screen.dart';
import '../features/pull_request_list/pull_request_list_screen.dart';
import '../features/pull_request_overview/pull_request_screen.dart';
import '../features/review_actions/merge_screen.dart';
import '../features/settings/settings_screen.dart';
import '../git_providers/session.dart';

const signInPath = '/sign-in';
const accountPath = '/account';
const addAccountPath = '/account/add';
const repositoriesPath = '/repositories';
const settingsPath = '/settings';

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

/// A screen that starts again after switching accounts.
class _PerUser extends ConsumerWidget {
  const _PerUser(this.screen);

  final Widget Function({Key? key}) screen;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      screen(key: ValueKey(ref.watch(userIdProvider)));
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    redirect: (_, state) {
      final session = ref.read(sessionProvider);
      final path = state.uri.path;
      final needed = !session.isSignedIn
          ? signInPath
          : session.needsRepositories &&
                path != accountPath &&
                path != addAccountPath
          ? repositoriesPath
          : path == signInPath
          ? '/'
          : null;
      return needed == path ? null : needed;
    },
    routes: [
      GoRoute(
        path: signInPath,
        builder: (context, state) => _PerUser(SignInScreen.new),
      ),
      GoRoute(
        path: accountPath,
        builder: (context, state) => const AccountScreen(),
      ),
      GoRoute(
        path: addAccountPath,
        builder: (context, state) => const SignInScreen(isAdding: true),
      ),
      GoRoute(
        path: repositoriesPath,
        builder: (context, state) => _PerUser(RepositoriesScreen.new),
      ),
      GoRoute(
        path: settingsPath,
        builder: (context, state) => const SettingsScreen(),
      ),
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
  ref
    // Only when it decides which screens can open, because this closes the ones
    // on top.
    ..listen(
      sessionProvider.select((it) => (it.isSignedIn, it.needsRepositories)),
      (_, _) => router.refresh(),
    )
    ..onDispose(router.dispose);
  return router;
});
