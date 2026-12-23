import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../features/pull_request_list/pull_request_list_screen.dart';

final routerProvider = Provider<GoRouter>((ref) {
  final router = GoRouter(
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => const PullRequestListScreen(),
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
