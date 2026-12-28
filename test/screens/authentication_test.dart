import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:pr_eagle/app/app.dart';
import 'package:pr_eagle/app/widgets/action_button.dart';
import 'package:pr_eagle/features/authentication/repositories_screen.dart';
import 'package:pr_eagle/features/authentication/sign_in_screen.dart';
import 'package:pr_eagle/features/comments/comment_thread_view.dart';
import 'package:pr_eagle/features/comments/comments.dart';
import 'package:pr_eagle/features/review_actions/review_actions.dart';
import 'package:pr_eagle/git_providers/account.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/session.dart';

import '../support/app.dart';
import '../support/fake_bitbucket.dart';
import '../support/fake_github.dart';

const account = Account(
  login: FakeBitbucket.email,
  token: FakeBitbucket.token,
  personId: FakeBitbucket.me,
  name: 'Milda E.',
  repositories: ['acme-pay/billing-api', 'acme-pay/reports'],
);

const other = Account(
  login: FakeBitbucket.otherEmail,
  token: FakeBitbucket.otherToken,
  personId: FakeBitbucket.other,
  name: 'Jonas L.',
  repositories: ['acme-pay/billing-api'],
);

const third = Account(
  login: 'a-very-long-address-of-somebody@subsidiary.example.com',
  token: '',
  personId: '{third}',
  name: 'Somebody With A Rather Long Name',
);

String base64Of(Account account) =>
    'Basic ${base64Encode(utf8.encode('${account.login}:${account.token}'))}';

void main() {
  setUpAll(loadFonts);

  Future<Account?> stored() async =>
      (await const AccountStorage().read()).current;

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
    await tester.tap(find.byTooltip(RegExp('^Account')));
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
    await tester.tap(find.byTooltip(RegExp('^Account')));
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
    await tester.tap(find.byTooltip(RegExp('^Account')));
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
    await tester.tap(find.byTooltip(RegExp('^Account')));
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

    await tester.tap(find.byTooltip(RegExp('^Account')));
    await tester.pumpAndSettle();
    SafeStorage.current.isBroken = true;
    await signOut();
    expect(find.text('The token could not be deleted.'), findsOneWidget);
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
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Use demo data'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Use demo data');
    expect(find.textContaining('Demo data /'), findsOneWidget);
    await tester.tap(find.byTooltip(RegExp('^Account')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Leave the demo');
    expect(find.byType(SignInScreen), findsOneWidget);
    expect(site.requests, isEmpty);
  });

  group('GitHub', () {
    const gitHubAccount = Account(
      site: GitSite.github,
      login: FakeGitHub.login,
      token: FakeGitHub.token,
      personId: FakeGitHub.me,
      name: 'Milda E.',
      repositories: ['acme-pay/billing-api'],
    );

    testWidgets('signs in with only a token', (tester) async {
      final site = FakeBitbucket(), gitHub = FakeGitHub();
      await openBitbucket(tester, site, gitHub: gitHub);
      await signInToGitHub(tester, token: 'wrong');
      expect(find.text('GitHub did not accept this token.'), findsOne);
      expect(await stored(), isNull);
      await signInToGitHub(tester, token: ' ${FakeGitHub.token}\n');

      expect(find.byType(RepositoriesScreen), findsOne);
      expect(find.text('Owner'), findsOne);
      await tapText(tester, 'billing-api');
      await tapText(tester, 'Follow 1 repository');
      expect(find.text('GitHub / acme-pay'), findsOne);
      await tapText(tester, 'All open');
      expect(find.textContaining('billing-api #'), findsWidgets);
      final account = (await stored())!;
      expect((account.site, account.login), (GitSite.github, 'milda'));
      expect(account.repositories, ['acme-pay/billing-api']);
      expect(site.requests, isEmpty);
    });

    testWidgets('never gets the token of the other site', (tester) async {
      await openBitbucket(tester, FakeBitbucket(), gitHub: FakeGitHub());
      await tester.enterText(find.byType(TextField).last, FakeBitbucket.token);
      await tester.pumpAndSettle();
      await tapText(tester, 'GitHub');
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, isEmpty);
    });

    testWidgets('is there beside Bitbucket, and each has its own requests', (
      tester,
    ) async {
      final site = FakeBitbucket(), gitHub = FakeGitHub();
      await openBitbucket(tester, site, gitHub: gitHub, stored: account);
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
      await tapText(tester, 'Add an account');
      await signInToGitHub(tester);
      await tapText(tester, 'billing-api');
      await tapText(tester, 'Follow 1 repository');
      expect(find.text('GitHub / acme-pay'), findsOne);

      final before = gitHub.requests.length;
      await tester.tap(find.byTooltip('Account milda'));
      await tester.pumpAndSettle();
      expect(find.text('Bitbucket / acme-pay'), findsOne);
      await tapText(tester, account.login);
      expect(find.text('Bitbucket / acme-pay'), findsOne);
      expect(gitHub.requests, hasLength(before));
      final all = await const AccountStorage().read();
      expect(all.all.map((each) => each.site), GitSite.values);
      expect(all.current!.site, GitSite.bitbucket);
    });

    testWidgets('an expired token asks for one of the same site', (
      tester,
    ) async {
      await openBitbucket(
        tester,
        FakeBitbucket(),
        gitHub: FakeGitHub(),
        stored: gitHubAccount.copyWith(token: ''),
      );
      expect(find.text('Sign in to GitHub'), findsOne);
      expect(find.textContaining('has expired'), findsOne);
      await tapText(tester, 'Bitbucket');
      expect(find.textContaining('has expired'), findsNothing);
      await signInToGitHub(tester);
      expect(find.text('GitHub / acme-pay'), findsOne);
    });

    testWidgets('offers only what works on the own pull request', (
      tester,
    ) async {
      final gitHub = FakeGitHub();
      final own = (await gitHub.demo.pullRequests(
        PullRequestTab.mine,
      )).firstWhere((each) => each.deletesSourceBranch && !each.isDraft);
      await openBitbucket(
        tester,
        FakeBitbucket(),
        gitHub: gitHub,
        stored: gitHubAccount.copyWith(repositories: [own.id.repository]),
      );
      await tapText(tester, 'Mine');
      await tapText(tester, own.title);
      ActionButton button(String text) =>
          tester.widget(find.widgetWithText(ActionButton, text));
      expect(button('Approve').onPressed, isNull);
      expect(button('Merge').onPressed, isNotNull);
      await tester.tap(find.widgetWithText(ActionButton, 'Merge'));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).last, const Offset(0, -600));
      await tester.pumpAndSettle();
      final option = tester.widget<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect((option.value, option.enabled), (true, false));
      expect(find.text('The repository is set to do this.'), findsOne);
    });

    testWidgets('lets the text of a review change, but not go', (tester) async {
      final gitHub = FakeGitHub()..reviewText = 'Looks good to me';
      await openBitbucket(
        tester,
        FakeBitbucket(),
        gitHub: gitHub,
        stored: gitHubAccount,
      );
      await tapText(tester, 'All open');
      await tapText(tester, 'Cache exchange rates');
      await tapText(tester, 'Comments');
      Finder inReview(Finder button) => find.descendant(
        of: find.ancestor(
          of: find.text('Looks good to me'),
          matching: find.byType(CommentThreadView),
        ),
        matching: button,
      );
      expect(inReview(find.byTooltip('Edit your comment')), findsOne);
      expect(inReview(find.byTooltip('Delete your comment')), findsNothing);
    });

    testWidgets('has answers only to comments in files', (tester) async {
      final gitHub = FakeGitHub();
      await gitHub.demo.addComment((
        repository: 'acme-pay/billing-api',
        number: 482,
      ), 'On all of it');
      await openBitbucket(
        tester,
        FakeBitbucket(),
        gitHub: gitHub,
        stored: gitHubAccount,
      );
      await tapText(tester, 'All open');
      await tapText(tester, 'Retry failed webhooks');
      await tapText(tester, 'Comments');
      final seen = <bool>{};
      for (var i = 0; i < 4; i++) {
        for (final view in tester.widgetList<CommentThreadView>(
          find.byType(CommentThreadView),
        )) {
          if (view.thread.isResolved) continue;
          final isInFile = view.thread.place != null;
          seen.add(isInFile);
          for (final button in [
            find.text('Reply'),
            find.byTooltip('Resolve'),
          ]) {
            expect(
              find.descendant(of: find.byWidget(view), matching: button),
              isInFile ? findsOne : findsNothing,
            );
          }
        }
        await tester.drag(
          find.byType(CommentThreadView).first,
          const Offset(0, -300),
        );
        await tester.pumpAndSettle();
      }
      expect(seen, {true, false});
    });
  });

  group('several accounts', () {
    const id = (repository: 'acme-pay/billing-api', number: 482);
    late FakeBitbucket site;

    Future<void> open(WidgetTester tester, {Account first = account}) =>
        openBitbucket(
          tester,
          site = FakeBitbucket(),
          stored: first,
          others: [other],
        );

    ProviderContainer containerOf(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(PrEagleApp)));

    Future<void> openAccounts(WidgetTester tester) async {
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
    }

    /// Goes to the list first, however many screens are above it.
    Future<void> switchTo(WidgetTester tester, String email) async {
      while (find.byTooltip('Back').evaluate().isNotEmpty) {
        await tester.tap(find.byTooltip('Back').last);
        await tester.pumpAndSettle();
      }
      await openAccounts(tester);
      await tapText(tester, email);
    }

    /// Who sent the requests that start like this.
    Set<String?> sendersOf(String request) => {
      for (final (index, each) in site.requests.indexed)
        if (each.startsWith(request)) site.senders[index],
    };

    testWidgets('one more can be added, and is kept', (tester) async {
      await openBitbucket(tester, FakeBitbucket(), stored: account);
      await openAccounts(tester);
      expect(find.text('Other accounts'), findsNothing);
      await tapText(tester, 'Add an account');
      expect(find.text('Add a Bitbucket account'), findsOne);
      expect(find.textContaining('has expired'), findsNothing);
      expect(find.text(FakeBitbucket.email), findsNothing);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Add an account');

      await signIn(tester, email: other.login, token: 'wrong');
      expect(find.textContaining('did not accept this email'), findsOne);
      expect((await stored())!.personId, account.personId);
      await signIn(tester, email: other.login, token: other.token);
      expect(find.byType(RepositoriesScreen), findsOne);
      await tapText(tester, 'ledger-core');
      await tapText(tester, 'Follow 1 repository');
      await tapText(tester, 'All open');
      expect(find.textContaining('ledger-core #'), findsWidgets);
      expect(find.textContaining('billing-api #'), findsNothing);

      final all = await const AccountStorage().read();
      expect(all.all.map((each) => each.name), ['Milda E.', 'Jonas L.']);
      expect(all.currentId, other.personId);
      expect(all.of(account.personId)!.repositories, account.repositories);

      await openAccounts(tester);
      await tapText(tester, account.login);
      expect(find.text('All open'), findsNothing);
      expect(find.textContaining('billing-api #'), findsWidgets);
      expect(find.textContaining('ledger-core #'), findsNothing);
      expect((await stored())!.personId, account.personId);
    });

    testWidgets('adding a known one gives it the new token', (tester) async {
      await open(tester, first: account.copyWith(token: 'older'));
      expect(find.byType(SignInScreen), findsOne);
      await tapText(tester, other.login);
      await openAccounts(tester);
      await tester.ensureVisible(find.text('Add an account'));
      await tapText(tester, 'Add an account');
      await signIn(tester);
      // It still follows the same.
      expect(find.textContaining('billing-api #'), findsWidgets);
      final all = await const AccountStorage().read();
      expect(all.all, hasLength(2));
      expect(all.current!.token, account.token);
      expect(all.current!.repositories, account.repositories);
    });

    testWidgets('an approval stays with who gave it', (tester) async {
      await open(tester);
      await tapText(tester, 'Retry failed webhooks');
      final gate = site.gate = Completer();
      await tester.tap(find.text('Approve'));
      await tester.pump();
      // Loading cannot settle now.
      await tester.tap(find.byTooltip('Back'));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.text(other.login));
      await tester.pump(const Duration(seconds: 1));
      final sent = site.requests.length;
      gate.complete();
      await tester.pumpAndSettle();
      expect(sendersOf('POST'), {account.login});
      expect(
        site.senders.skip(sent).toSet(),
        containsAll([account.login, other.login]),
      );
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a comment is deleted by who wanted it', (tester) async {
      await open(tester);
      await tapText(tester, 'Retry failed webhooks');
      await tapText(tester, 'Comments 5');
      await tester.tap(find.byTooltip('Delete your comment').first);
      await tester.pumpAndSettle();
      await switchTo(tester, other.login);
      expect(sendersOf('DELETE'), isEmpty);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(sendersOf('DELETE'), {account.login});
    });

    testWidgets('each keeps their own unsent texts', (tester) async {
      await open(tester);
      final container = containerOf(tester);
      String? draft() => container.read(draftsProvider).of(id, onPullRequest);
      Iterable<String> failed() => container
          .read(pendingCommentsProvider(id))
          .values
          .map((each) => each.comment.text);

      container.read(draftsProvider).keep(id, onPullRequest, 'Draft');
      container.read(declineReasonProvider(id)).text = 'Reason';
      final gate = site.gate = Completer();
      container.read(pendingCommentsProvider(id).notifier).add('Failed');
      await tester.pump();
      container.read(sessionProvider.notifier).switchTo(other.personId);
      await tester.pump();
      site.instead = (_) => http.Response('', 503);
      gate.complete();
      await tester.pumpAndSettle();
      expect(draft(), isNull);
      expect(failed(), isEmpty);
      expect(container.read(declineReasonProvider(id)).text, isEmpty);
      container.read(draftsProvider).keep(id, onPullRequest, 'Of Jonas');

      site.instead = null;
      container.read(sessionProvider.notifier).switchTo(account.personId);
      await tester.pumpAndSettle();
      expect(draft(), 'Draft');
      expect(failed(), ['Failed']);
      expect(container.read(declineReasonProvider(id)).text, 'Reason');

      // Signing out deletes only the texts of that account.
      await container.read(sessionProvider.notifier).signOut(other.personId);
      await tester.pumpAndSettle();
      expect(draft(), 'Draft');
      expect(failed(), ['Failed']);
    });

    testWidgets('signing out leaves the others', (tester) async {
      await open(tester);
      await openAccounts(tester);
      await tapText(tester, 'Sign out');
      expect(find.text('Sign out ${account.login}?'), findsOne);
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('billing-api #'), findsWidgets);
      await openAccounts(tester);
      expect(find.text(account.login), findsNothing);
      expect(find.text(other.login), findsOne);
      expect(find.text('Other accounts'), findsNothing);
      final all = await const AccountStorage().read();
      expect(all.all.map((each) => each.personId), [other.personId]);
      expect(all.currentId, other.personId);
    });

    testWidgets('one that is not in use can be signed out', (tester) async {
      await open(tester);
      await openAccounts(tester);
      await tester.tap(find.byTooltip('Sign out ${other.login}'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();
      expect(find.text(other.login), findsNothing);
      expect((await stored())!.personId, account.personId);
      expect((await const AccountStorage().read()).all, hasLength(1));
    });

    testWidgets('an expired token ends only its own account', (tester) async {
      await open(tester);
      // The answer comes after switching.
      final gate = site.gate = Completer();
      final container = containerOf(tester);
      container.read(pendingCommentsProvider(id).notifier).add('Late');
      await tester.pump();
      container.read(sessionProvider.notifier).switchTo(other.personId);
      final last = base64Of(account);
      site.instead = (request) => request.headers['Authorization'] == last
          ? http.Response('', 401)
          : null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.byType(SignInScreen), findsNothing);

      await openAccounts(tester);
      expect(find.text('Needs a new token'), findsOne);
      await tapText(tester, account.login);
      expect(find.byType(SignInScreen), findsOne);
      expect(find.textContaining('has expired'), findsOne);
      expect(
        tester.widget<TextField>(find.byType(TextField).first).controller!.text,
        account.login,
      );
      // There is a way back without a new token.
      await tester.ensureVisible(find.text(other.login));
      await tapText(tester, other.login);
      expect(find.byType(SignInScreen), findsNothing);
      expect(find.textContaining('billing-api #'), findsWidgets);
    });

    /// Taps while something is on its way, so the app cannot settle.
    Future<void> tapNow(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
    }

    testWidgets('leaving while signing in changes nothing', (tester) async {
      await openBitbucket(tester, site = FakeBitbucket(), stored: account);
      await openAccounts(tester);
      await tapText(tester, 'Add an account');
      final gate = site.gate = Completer();
      final [name, token] = find.byType(TextField).evaluate().toList();
      await tester.enterText(find.byWidget(name.widget), other.login);
      await tester.enterText(find.byWidget(token.widget), other.token);
      await tester.pump();
      await tapNow(tester, find.text('Sign in'));
      await tapNow(tester, find.byTooltip('Back'));
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Account'), findsOne);
      expect((await const AccountStorage().read()).all, hasLength(1));
    });

    testWidgets('choosing one while signing in to another counts', (
      tester,
    ) async {
      await open(tester, first: account.copyWith(token: ''));
      final gate = site.gate = Completer();
      await tester.enterText(find.byType(TextField).last, account.token);
      await tester.pump();
      await tapNow(tester, find.text('Sign in'));
      await tester.ensureVisible(find.text(other.login));
      await tapNow(tester, find.text(other.login));
      gate.complete();
      await tester.pumpAndSettle();
      expect((await stored())!.personId, other.personId);
      expect(find.byType(SignInScreen), findsNothing);
    });

    testWidgets('never shows the repositories of another one', (tester) async {
      await openBitbucket(
        tester,
        site = FakeBitbucket()
          ..otherRepositories = {
            'jonas': ['private'],
          },
        stored: account.copyWith(repositories: []),
        others: [other.copyWith(repositories: [])],
      );
      expect(find.text('billing-api'), findsOne);
      await openAccounts(tester);
      final gate = site.gate = Completer();
      await tapNow(tester, find.text(other.login));
      expect(find.byType(RepositoriesScreen), findsOne);
      expect(find.text('billing-api'), findsNothing);
      expect(find.text('acme-pay'), findsNothing);
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('private'), findsOne);
    });

    testWidgets('never shows a pull request as another one saw it', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Retry failed webhooks');
      final approving = site.gate = Completer();
      await tapNow(tester, find.text('Approve'));
      await tapNow(tester, find.byTooltip('Back'));
      await tapNow(tester, find.byTooltip(RegExp('^Account')));
      site.gate = null;
      await tapNow(tester, find.text(other.login));
      final loading = site.gate = Completer();
      await tapNow(tester, find.textContaining('Retry failed webhooks'));
      expect(find.text('You'), findsNothing);
      expect(find.text('Approve'), findsNothing);
      loading.complete();
      approving.complete();
      await tester.pumpAndSettle();
      // Jonas has approved it before.
      expect(find.text('Approved'), findsAtLeast(2));
      expect(sendersOf('POST'), {account.login});
    });

    testWidgets('declining and drafts stay with who started them', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Retry failed webhooks');
      final container = containerOf(tester);
      final actions = container.read(reviewActionsProvider(id).notifier);
      container.read(declineReasonProvider(id)).text = 'Not needed';
      for (final action in [() => actions.setDraft(true), actions.decline]) {
        container.read(sessionProvider.notifier).switchTo(account.personId);
        await tester.pumpAndSettle();
        final gate = site.gate = Completer();
        final done = action();
        await tester.pump();
        container.read(sessionProvider.notifier).switchTo(other.personId);
        await tester.pump();
        gate.complete();
        await tester.pumpAndSettle();
        await done;
      }
      expect(sendersOf('PUT'), {account.login});
      expect(sendersOf('POST'), {account.login});
      expect(
        site.requests.where((each) => each.endsWith('/decline')),
        hasLength(1),
      );
    });

    testWidgets('declining goes on after leaving and switching', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Retry failed webhooks');
      final container = containerOf(tester);
      container.read(declineReasonProvider(id)).text = 'Not needed';
      final gate = site.gate = Completer();
      final done = container.read(reviewActionsProvider(id).notifier).decline();
      await tapNow(tester, find.byTooltip('Back'));
      container.read(sessionProvider.notifier).switchTo(other.personId);
      await tester.pump(const Duration(seconds: 1));
      gate.complete();
      await tester.pumpAndSettle();
      await done;
      expect(sendersOf('POST'), {account.login});
      expect(
        site.requests.where((each) => each.endsWith('/decline')),
        hasLength(1),
      );
    });

    testWidgets('asks nothing for the list of the one before', (tester) async {
      await open(tester);
      await tapText(tester, 'All open');
      expect(find.textContaining('reports #'), findsWidgets);
      expect(find.byTooltip('Account ${account.login}'), findsOne);
      await switchTo(tester, other.login);
      expect(find.byTooltip('Account ${other.login}'), findsOne);
      final asked = [
        for (final (index, each) in site.requests.indexed)
          if (site.senders[index] == other.login) each,
      ];
      expect(asked.first, endsWith('/billing-api/pullrequests'));
      expect(asked.where((each) => each.contains('/reports/')), isEmpty);
    });

    testWidgets('signing out leads to the list of the next one', (
      tester,
    ) async {
      await openBitbucket(
        tester,
        FakeBitbucket(),
        stored: account.copyWith(repositories: []),
        others: [other],
      );
      expect(find.byType(RepositoriesScreen), findsOne);
      await openAccounts(tester);
      await tapText(tester, 'Sign out');
      await tester.tap(find.text('Sign out').last);
      await tester.pumpAndSettle();
      expect(find.byType(RepositoriesScreen), findsNothing);
      expect(find.textContaining('billing-api #'), findsWidgets);
    });

    testWidgets('one without repositories asks for its own', (tester) async {
      await openBitbucket(
        tester,
        FakeBitbucket(),
        stored: account,
        others: [other.copyWith(repositories: [])],
      );
      await openAccounts(tester);
      await tapText(tester, other.login);
      expect(find.byType(RepositoriesScreen), findsOne);
      await tapText(tester, 'reports');
      await openAccounts(tester);
      await tapText(tester, account.login);
      expect(find.byType(RepositoriesScreen), findsNothing);
      expect(find.textContaining('billing-api #'), findsWidgets);
    });

    for (final size in [const Size(320, 568), landscape]) {
      testWidgets('fit in large text on $size', (tester) async {
        await openBitbucket(
          tester,
          FakeBitbucket(),
          stored: account,
          others: [other, third],
          size: size,
          textScale: 2,
        );
        await openAccounts(tester);
        await tester.scrollUntilVisible(
          find.text('Add an account'),
          200,
          scrollable: find.byType(Scrollable).last,
        );
        expect(tester.takeException(), isNull);
      });
    }
  });

  for (final size in [const Size(320, 568), landscape]) {
    testWidgets('fits large text on $size', (tester) async {
      await openBitbucket(tester, FakeBitbucket(), size: size, textScale: 2);
      await signIn(tester);
      await tapText(tester, 'billing-api');
      await tapText(tester, 'Follow 1');
      await tester.tap(find.byTooltip(RegExp('^Account')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Sign out'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
