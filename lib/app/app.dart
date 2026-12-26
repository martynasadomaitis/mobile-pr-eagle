import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/settings/theme_setting.dart';
import 'router.dart';
import 'theme.dart';

class PrEagleApp extends ConsumerWidget {
  const PrEagleApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'PR Eagle',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      darkTheme: buildTheme(Brightness.dark),
      themeMode: ref.watch(themeProvider),
      // Some colours cannot change step by step, so all change at once.
      themeAnimationStyle: AnimationStyle.noAnimation,
      routerConfig: ref.watch(routerProvider),
    );
  }
}
