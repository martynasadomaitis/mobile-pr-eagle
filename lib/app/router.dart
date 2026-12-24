import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/code_viewer/prototype/code_viewer_prototype_screen.dart';
import '../features/pull_request_list/pull_request_list_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const PullRequestListScreen(),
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
