import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../../app/widgets/toolbar.dart';
import 'theme_setting.dart';

/// Choices about the app itself, which are kept on this phone.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => ToolbarScreen(
    backgroundColor: context.colors.surface,
    toolbar: const Toolbar(title: 'Settings'),
    child: SafeArea(
      top: false,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(20, Toolbar.rowHeight + 18, 20, 24),
        children: [
          const Text(
            'Theme',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 4),
          RadioGroup<ThemeMode>(
            groupValue: ref.watch(themeProvider),
            onChanged: (mode) =>
                unawaited(ref.read(themeProvider.notifier).choose(mode!)),
            child: Column(
              children: [
                for (final (mode, label) in const [
                  (ThemeMode.system, 'Same as the phone'),
                  (ThemeMode.light, 'Light'),
                  (ThemeMode.dark, 'Dark'),
                ])
                  RadioListTile(
                    value: mode,
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    horizontalTitleGap: 6,
                    activeColor: context.colors.ink,
                    title: Text(label, style: const TextStyle(fontSize: 15)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Divider(height: 1),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text(
              'Open-source licenses',
              style: TextStyle(fontSize: 15),
            ),
            trailing: Icon(Icons.chevron_right, color: context.colors.mutedInk),
            onTap: () =>
                showLicensePage(context: context, applicationName: 'PR Eagle'),
          ),
        ],
      ),
    ),
  );
}
