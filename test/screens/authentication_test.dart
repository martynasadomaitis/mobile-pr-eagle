import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/features/authentication/repositories_screen.dart';
import 'package:pr_eagle/features/authentication/sign_in_screen.dart';
import 'package:pr_eagle/features/comments/comments.dart';
import 'package:pr_eagle/features/review_actions/review_actions.dart';
import 'package:pr_eagle/git_providers/account.dart';

import '../support/app.dart';
import '../support/fake_bitbucket.dart';

const account = Account(
  email: FakeBitbucket.email,
  token: FakeBitbucket.token,
  personId: FakeBitbucket.me,
  name: 'Milda E.',
  repositories: ['acme-pay/billing-api', 'acme-pay/reports'],
);

void main() {
  setUpAll(loadFonts);

  Future<Account?> stored() => const AccountStorage().read();

  testWidgets('signs in, follows repositories and shows their pull requests', (
    tester,
  ) async {
    await openBitbucket(tester, FakeBitbucket());
    expect(find.byType(SignInScreen), findsOneWidget);
    // Pasting can add spaces and line breaks.
    await signIn(tester, token: ' ${FakeBitbucket.token}\n');

    expect(find.byType(RepositoriesScreen), findsOneWidget);
    expect((await stored())!.token, FakeBitbucket.token);
    await tapText(tester, 'Follow repositories');
    expect(find.byType(RepositoriesScreen), findsOneWidget);
    await tapText(tester, 'billing-api');
    await tapText(tester, 'Follow 1 repository');

    expect(find.text('Bitbucket / acme-pay'), findsOneWidget);
    await tapText(tester, 'All open');
    expect(find.textContaining('billing-api #'), findsWidgets);
    expect(find.textContaining('reports #'), findsNothing);
    expect((await stored())!.repositories, ['acme-pay/billing-api']);
  });

  testWidgets('a wrong token is told, and nothing is stored', (tester) async {
    await openBitbucket(tester, FakeBitbucket());
    await signIn(tester, token: 'wrong');
    expect(find.textContaining('did not accept this email'), findsOneWidget);
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(await stored(), isNull);
    await signIn(tester);
    expect(find.byType(RepositoriesScreen), findsOneWidget);
  });

  testWidgets('a stored account opens the list', (tester) async {
    await openBitbucket(tester, FakeBitbucket(), stored: account);
    expect(find.textContaining('Retry failed webhooks'), findsOneWidget);
  });

  testWidgets('an expired token returns to signing in, and keeps the rest', (
    tester,
  ) async {
    final site = FakeBitbucket();
    await openBitbucket(tester, site, stored: account);
    await tapText(tester, 'Retry failed webhooks');
    site.instead = (_) => http.Response('', 401);
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();

    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.textContaining('has expired'), findsOneWidget);
    expect(find.text(FakeBitbucket.email), findsOneWidget);
    expect((await stored())!.token, isEmpty);

    site.instead = null;
    await signIn(tester);
    expect(find.textContaining('Retry failed webhooks'), findsOneWidget);
    expect((await stored())!.repositories, account.repositories);
  });

  testWidgets('changes the repositories from the account screen', (
    tester,
  ) async {
    final site = FakeBitbucket();
    await openBitbucket(tester, site, stored: account);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('Milda E.'), findsOneWidget);
    await tapText(tester, 'Change');
    // Followed ones come first.
    expect(
      tester.getTopLeft(find.text('reports')).dy,
      lessThan(tester.getTopLeft(find.text('billing-web')).dy),
    );
    await tapText(tester, 'reports');
    await tapText(tester, 'Follow 1 repository');
    expect(find.text('Account'), findsOneWidget);
    expect(find.text('reports'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tapText(tester, 'All open');
    expect(find.textContaining('reports #'), findsNothing);
  });

  testWidgets('never shows the list of before', (tester) async {
    final site = FakeBitbucket();
    await openBitbucket(tester, site, stored: account);
    await tapText(tester, 'All open');
    expect(find.textContaining('billing-api #'), findsWidgets);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Change');
    await tapText(tester, 'billing-api');
    site.instead = (request) => request.url.path.endsWith('/pullrequests')
        ? http.Response('', 503)
        : null;
    await tapText(tester, 'Follow 1 repository');
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.textContaining('billing-api #'), findsNothing);
    expect(find.textContaining('has a problem'), findsOneWidget);
    expect(find.text('All open'), findsOneWidget);
  });

  for (final sameUser in [true, false]) {
    testWidgets('an unsaved title is ${sameUser ? 'kept' : 'gone'} for '
        '${sameUser ? 'the same' : 'another'} user', (tester) async {
      final site = FakeBitbucket();
      await openBitbucket(tester, site, stored: account);
      Future<void> openEditor() async {
        await tapText(tester, 'Retry failed webhooks');
        await tester.tap(find.byTooltip('Edit title and description'));
        await tester.pumpAndSettle();
      }

      await openEditor();
      await tester.enterText(find.byType(TextField).first, 'A better title');
      await tester.pump();
      site.instead = (_) => http.Response('', 401);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);

      site.instead = (request) => sameUser || request.url.path != '/2.0/user'
          ? null
          : http.Response('{"uuid": "{b}", "display_name": "B"}', 200);
      await signIn(tester);
      if (!sameUser) {
        await tapText(tester, 'billing-api');
        await tapText(tester, 'Follow 1');
        await tapText(tester, 'All open');
      }
      await openEditor();
      expect(
        find.text('A better title'),
        sameUser ? findsOneWidget : findsNothing,
      );
      if (!sameUser) return;
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(find.text('A better title'), findsOneWidget);
      expect(site.requests, contains(startsWith('PUT ')));
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
    });

    testWidgets('unsent texts are ${sameUser ? 'kept' : 'gone'} for '
        '${sameUser ? 'the same' : 'another'} user', (tester) async {
      final site = FakeBitbucket();
      await openBitbucket(tester, site, stored: account);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PrEagleApp)),
      );
      const id = (repository: 'acme-pay/billing-api', number: 482);
      container.read(draftsProvider).keep(id, onPullRequest, 'Draft');
      site.instead = (_) => http.Response('', 401);
      container.read(pendingCommentsProvider(id).notifier).add('Failed');
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsOneWidget);

      site.instead = (request) => sameUser || request.url.path != '/2.0/user'
          ? null
          : http.Response('{"uuid": "{b}", "display_name": "B"}', 200);
      await signIn(tester);
      expect(
        container.read(draftsProvider).of(id, onPullRequest),
        sameUser ? 'Draft' : null,
      );
      expect(
        container.read(pendingCommentsProvider(id)),
        hasLength(sameUser ? 1 : 0),
      );
      expect(
        find.byType(RepositoriesScreen),
        sameUser ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('switches to another workspace', (tester) async {
    await openBitbucket(tester, FakeBitbucket(), stored: account);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Change');
    await tester.tap(find.text('acme-pay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('side-project').last);
    await tester.pumpAndSettle();
    expect(find.text('Follow repositories'), findsOneWidget);
    await tapText(tester, 'notes');
    await tapText(tester, 'Follow 1 repository');
    expect(find.text('Repositories in side-project'), findsOneWidget);
    expect((await stored())!.repositories, ['side-project/notes']);
  });

  testWidgets('finds repositories and tries again after an error', (
    tester,
  ) async {
    final site = FakeBitbucket()
      ..instead = (request) => request.url.path.endsWith('/acme-pay')
          ? http.Response('', 429)
          : null;
    await openBitbucket(
      tester,
      site,
      stored: account.copyWith(repositories: []),
    );
    expect(find.textContaining('Too many requests'), findsOneWidget);
    site.instead = null;
    await tapText(tester, 'Try again');
    await tester.enterText(find.byType(TextField), 'BILL');
    await tester.pumpAndSettle();
    expect(find.byType(CheckboxListTile), findsNWidgets(2));
    await tester.enterText(find.byType(TextField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No repositories match.'), findsOneWidget);
  });

  testWidgets('signs out also before choosing repositories', (tester) async {
    await openBitbucket(
      tester,
      FakeBitbucket(),
      stored: account.copyWith(repositories: []),
    );
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Sign out');
    await tapText(tester, 'Stay signed in');
    expect(await stored(), isNotNull);
    await tapText(tester, 'Sign out');
    await tester.tap(find.text('Sign out').last);
    await tester.pumpAndSettle();
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(find.textContaining('has expired'), findsNothing);
    expect(await stored(), isNull);
  });

  testWidgets('signing out deletes unsent texts, but only if it works', (
    tester,
  ) async {
    await openBitbucket(tester, FakeBitbucket(), stored: account);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(PrEagleApp)),
    );
    const id = (repository: 'acme-pay/billing-api', number: 482);
    String? draft() => container.read(draftsProvider).of(id, onPullRequest);
    container.read(draftsProvider).keep(id, onPullRequest, 'Draft');
    container.read(declineReasonProvider(id)).text = 'Reason';
    Future<void> signOut() async {
      await tapText(tester, 'Sign out');
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();
    }

    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    SafeStorage.current.isBroken = true;
    await signOut();
    expect(find.text('Your token could not be deleted.'), findsOneWidget);
    expect(draft(), 'Draft');
    SafeStorage.current.isBroken = false;
    await signOut();
    await signIn(tester);
    expect(find.byType(RepositoriesScreen), findsOneWidget);
    expect(draft(), isNull);
    expect(container.read(declineReasonProvider(id)).text, isEmpty);
  });

  testWidgets('tells when the phone cannot store anything', (tester) async {
    await openBitbucket(tester, FakeBitbucket());
    SafeStorage.current.isBroken = true;
    await signIn(tester);
    expect(find.textContaining('Something went wrong'), findsOneWidget);
    SafeStorage.current.isBroken = false;
    await signIn(tester);
    SafeStorage.current.isBroken = true;
    await tapText(tester, 'billing-api');
    await tapText(tester, 'Follow 1 repository');
    expect(find.text('Your choice could not be saved.'), findsOneWidget);
    expect(find.byType(RepositoriesScreen), findsOneWidget);
  });

  testWidgets('opens the demo and leaves it', (tester) async {
    final site = FakeBitbucket();
    await openBitbucket(tester, site);
    await tester.ensureVisible(find.text('Use demo data'));
    await tapText(tester, 'Use demo data');
    expect(find.textContaining('Demo data /'), findsOneWidget);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Leave the demo');
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(site.requests, isEmpty);
  });

  for (final size in [const Size(320, 568), landscape]) {
    testWidgets('fits large text on $size', (tester) async {
      await openBitbucket(tester, FakeBitbucket(), size: size, textScale: 2);
      await signIn(tester);
      await tapText(tester, 'billing-api');
      await tapText(tester, 'Follow 1');
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Sign out'), findsOneWidget);
    });
  }
}
