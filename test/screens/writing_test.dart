import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/app/widgets/action_button.dart';
import 'package:pr_eagle/app/widgets/change_counts.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/comments/comments.dart';
import 'package:pr_eagle/features/code_viewer/code_view.dart';
import 'package:pr_eagle/features/code_viewer/file_viewer_screen.dart';
import 'package:pr_eagle/features/edit_pull_request/edit_screen.dart';
import 'package:pr_eagle/features/pull_request_overview/pull_request_screen.dart';
import 'package:pr_eagle/features/review_actions/merge_screen.dart';
import 'package:pr_eagle/git_providers/demo/demo_git_provider.dart';
import 'package:pr_eagle/git_providers/git_provider.dart';
import 'package:pr_eagle/git_providers/providers.dart';

import '../support/app.dart';

const _id = (repository: 'acme-pay/billing-api', number: 482);
const _offline = GitException(GitFailure.offline);

/// Demo data that notes what was sent, and where sending can fail.
class _Provider extends DemoGitProvider {
  final sent = <String>[];

  /// Fails all sending while set.
  GitException? sendFailure;

  /// Does what was asked, but the answer gets lost.
  bool losesAnswers = false;

  /// Holds back everything sent until it completes.
  Completer<void>? gate;

  Future<T> _send<T>(String what, Future<T> Function() send) async {
    sent.add(what);
    await gate?.future;
    if (sendFailure case final failure?) throw failure;
    final answer = await send();
    if (losesAnswers) throw _offline;
    return answer;
  }

  @override
  Future<Comment> addComment(
    PullRequestId id,
    String text, {
    CommentPlace? place,
    String? commit,
    String? replyTo,
  }) => _send(
    'add $text',
    () => super.addComment(
      id,
      text,
      place: place,
      commit: commit,
      replyTo: replyTo,
    ),
  );

  @override
  Future<Comment> editComment(
    PullRequestId id,
    String commentId,
    String text,
  ) => _send('edit $text', () async {
    final answer = await super.editComment(id, commentId, text);
    await lateAnswer?.future;
    return answer;
  });

  /// Holds back the answer to a change that is already done.
  Completer<void>? lateAnswer;

  @override
  Future<void> deleteComment(PullRequestId id, String commentId) =>
      _send('delete $commentId', () => super.deleteComment(id, commentId));

  @override
  Future<void> setResolved(
    PullRequestId id,
    String commentId, {
    required bool isResolved,
  }) => _send(
    '${isResolved ? 'resolve' : 'reopen'} $commentId',
    () => super.setResolved(id, commentId, isResolved: isResolved),
  );

  @override
  Future<void> setApproved(PullRequestId id, {required bool isApproved}) =>
      _send(
        'approve $isApproved',
        () => super.setApproved(id, isApproved: isApproved),
      );

  @override
  Future<void> decline(PullRequestId id) =>
      _send('decline', () => super.decline(id));

  /// Holds back the comments until it completes.
  Completer<void>? commentsGate;

  @override
  Future<List<Comment>> comments(PullRequestId id) async {
    await commentsGate?.future;
    return super.comments(id);
  }

  /// Only loading fails while set.
  bool failsDetails = false;

  /// How many times loading fails from now on.
  int failsNextDetails = 0;

  /// What the author has pushed since.
  String? pushed;

  @override
  Future<PullRequest> pullRequest(PullRequestId id) async {
    if (failsDetails || failsNextDetails > 0) {
      failsNextDetails--;
      throw _offline;
    }
    final pullRequest = await super.pullRequest(id);
    return pushed == null ? pullRequest : pullRequest.copyWith(commit: pushed);
  }

  bool failsFiles = false;

  @override
  Future<List<ChangedFile>> changedFiles(Revision revision) =>
      failsFiles ? Future.error(_offline) : super.changedFiles(revision);

  MergeChoices? choices;

  @override
  Future<MergeResult> merge(PullRequestId id, MergeChoices choices) {
    this.choices = choices;
    return _send('merge', () => super.merge(id, choices));
  }

  @override
  Future<void> editPullRequest(
    PullRequestId id, {
    required String title,
    required String description,
  }) => _send(
    'edit pull request',
    () => super.editPullRequest(id, title: title, description: description),
  );

  @override
  Future<void> setDraft(PullRequestId id, {required bool isDraft}) =>
      _send('draft $isDraft', () => super.setDraft(id, isDraft: isDraft));
}

void main() {
  setUpAll(loadFonts);

  late _Provider provider;

  Future<void> open(
    WidgetTester tester, {
    String? tab,
    Size size = portrait,
    String pullRequest = 'Retry failed webhooks',
    Future<void> Function()? prepare,
  }) async {
    provider = _Provider();
    await prepare?.call();
    await openApp(tester, provider: provider, size: size);
    await tapText(tester, pullRequest);
    if (tab != null) await tapText(tester, tab);
  }

  Future<void> tapTip(WidgetTester tester, String tooltip) async {
    await tester.tap(find.byTooltip(tooltip).first);
    await tester.pumpAndSettle();
  }

  Future<void> write(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).last, text);
    await tester.pump();
  }

  /// Until a message at the bottom is gone.
  Future<void> waitForMessage(WidgetTester tester) async {
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  }

  /// Two taps before the screen has changed.
  Future<void> tapTwice(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.tap(finder, warnIfMissed: false);
    await tester.pumpAndSettle();
  }

  Future<void> approve(WidgetTester tester) async {
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
  }

  CodeView code(WidgetTester tester) => tester.widget(find.byType(CodeView));

  group('comments', () {
    testWidgets('are listed from the newest, and open the file there', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      expect(find.text('backoff.ts:16'), findsOne);
      expect(find.text('await sleep(backoff(i));'), findsOne);
      expect(
        [
          // Its first comment is older, but its last answer is the newest.
          for (final name in [
            'deliver.ts:20',
            'deliver.test.ts:26',
            'backoff.ts:16',
          ])
            tester.getTopLeft(find.text(name)).dy,
        ],
        orderedEquals([
          for (final reply in find.text('Reply').evaluate())
            closeTo(tester.getTopLeft(find.byWidget(reply.widget)).dy, 12),
        ]),
      );
      // Only on own comments.
      expect(find.byTooltip('Edit your comment'), findsExactly(2));

      await tapText(tester, 'deliver.ts:20');
      expect(find.byType(FileViewerScreen), findsOne);
      expect(find.textContaining('This also waits 16 s'), findsOne);
      expect(find.textContaining('Good catch'), findsNothing);
      await tapText(tester, '2 replies');
      expect(find.textContaining('Good catch'), findsOne);
    });

    testWidgets('a new one shows at once at the top', (tester) async {
      await open(tester, tab: 'Comments 5');
      provider.gate = Completer();
      await write(tester, '  Looks **good** to me ');
      await tapTip(tester, 'Send');
      expect(provider.sent, ['add Looks **good** to me']);
      expect(find.textContaining('sending…'), findsOne);
      expect(
        tester.getTopLeft(find.text('General comment')).dy,
        lessThan(tester.getTopLeft(find.text('deliver.ts:20')).dy),
      );
      expect(find.text('Comments 6'), findsOne);
      // It cannot be changed or answered yet.
      expect(find.byTooltip('Edit your comment'), findsExactly(2));

      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('just now'), findsOne);
      expect(find.byTooltip('Edit your comment'), findsExactly(3));
      expect(find.text('Comments 6'), findsOne);
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller!.text,
        '',
      );

      // The list behind it counts it too.
      await tapTip(tester, 'Back');
      expect(find.widgetWithText(CommentCount, '6'), findsOne);
    });

    testWidgets('one that could not be sent stays, to try again', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      provider.sendFailure = _offline;
      await write(tester, 'First try');
      await tapTip(tester, 'Send');
      expect(find.text(GitFailure.offline.message), findsOne);
      // Also after leaving the pull request.
      await tapTip(tester, 'Back');
      await tapText(tester, 'Retry failed webhooks');
      await tapText(tester, 'Comments 6');
      expect(find.text(GitFailure.offline.message), findsOne);

      await tapText(tester, 'Try again');
      expect(find.text(GitFailure.offline.message), findsOne);
      provider.sendFailure = null;
      await tester.tap(find.widgetWithText(TextButton, 'Edit'));
      await tester.pumpAndSettle();
      expect(find.text('First try'), findsExactly(2));
      await write(tester, 'Second try');
      await tapTip(tester, 'Save');
      expect(provider.sent.last, 'add Second try');
      expect(find.text(GitFailure.offline.message), findsNothing);
      expect(find.text('Second try'), findsOne);
      expect(find.text('Comments 6'), findsOne);

      provider.sendFailure = _offline;
      await write(tester, 'Never mind');
      await tapTip(tester, 'Send');
      await tapText(tester, 'Discard');
      expect(find.text('Never mind'), findsNothing);
      expect(find.text('Comments 6'), findsOne);
    });

    testWidgets('one whose answer got lost is not posted twice', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      provider.losesAnswers = true;
      await write(tester, 'Only once');
      await tapTip(tester, 'Send');
      expect(find.text(GitFailure.offline.message), findsOne);
      provider.losesAnswers = false;
      await tapText(tester, 'Try again');
      expect(provider.sent, ['add Only once']);
      expect(find.text(GitFailure.offline.message), findsNothing);
      expect(find.text('Only once'), findsOne);
      expect(find.text('Comments 6'), findsOne);
      expect(await provider.comments(_id), hasLength(6));
    });

    testWidgets('one that is there already can still be changed', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      provider.losesAnswers = true;
      await write(tester, 'First');
      await tapTip(tester, 'Send');
      Future<void> change(String text) async {
        await tester.tap(find.widgetWithText(TextButton, 'Edit'));
        await tester.pumpAndSettle();
        await write(tester, text);
        await tapTip(tester, 'Save');
      }

      await change('Second');
      await change('Third');
      provider.losesAnswers = false;
      await tapText(tester, 'Try again');
      expect(provider.sent, ['add First', 'edit Second', 'edit Third']);
      final all = await provider.comments(_id);
      expect(all, hasLength(6));
      expect(all.last.text, 'Third');
      expect(find.text('Third'), findsOne);
      expect(find.text('Comments 6'), findsOne);
    });

    testWidgets('one just sent with the same text stays as it is', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      await write(tester, 'Done');
      await tapTip(tester, 'Send');
      provider.sendFailure = _offline;
      await write(tester, 'Done');
      await tapTip(tester, 'Send');
      provider.sendFailure = null;
      await tester.tap(find.widgetWithText(TextButton, 'Edit'));
      await tester.pumpAndSettle();
      await write(tester, 'Done, and renamed');
      await tapTip(tester, 'Save');
      expect(provider.sent, ['add Done', 'add Done', 'add Done, and renamed']);
      final all = await provider.comments(_id);
      expect(
        [for (final each in all.skip(5)) each.text],
        ['Done', 'Done, and renamed'],
      );
    });

    testWidgets('one that is on its way is changed after that', (tester) async {
      await open(tester, tab: 'Comments 5');
      final pending = ProviderScope.containerOf(
        tester.element(find.byType(PullRequestScreen)),
      ).read(pendingCommentsProvider(_id).notifier);
      Comment waiting() => pending.state.values.single.comment;

      provider.gate = Completer();
      pending.add('One');
      await tester.pumpAndSettle();
      pending.edit(waiting(), 'Two');
      await tester.pumpAndSettle();
      expect(find.text('Two'), findsOne);
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(provider.sent, ['add One', 'edit Two']);
      expect(find.text('Two'), findsOne);
      expect(find.text('Comments 6'), findsOne);

      // Also when it fails.
      provider
        ..gate = Completer()
        ..sendFailure = _offline;
      pending.add('Three');
      await tester.pumpAndSettle();
      pending.edit(waiting(), 'Four');
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(waiting().text, 'Four');
      provider.sendFailure = null;
      await tapText(tester, 'Try again');
      expect(provider.sent.skip(2), ['add Three', 'add Four']);
      expect(await provider.comments(_id), hasLength(7));
    });

    testWidgets('an older one with the same text does not count', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      final old = (await provider.comments(
        _id,
      )).lastWhere((each) => each.author.isMe && each.replyTo == null);
      provider.sendFailure = _offline;
      await tester.tap(find.text('Reply').last);
      await tester.pumpAndSettle();
      await write(tester, old.text);
      await tapTip(tester, 'Send');
      provider.sendFailure = null;
      await tapText(tester, 'Try again');
      expect(provider.sent, hasLength(2));
      expect(await provider.comments(_id), hasLength(6));
    });

    testWidgets('can be answered and changed', (tester) async {
      await open(tester, tab: 'Comments 5');
      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      expect(find.text('Reply to Jonas L.'), findsOne);
      await write(tester, 'Good idea');
      await tapTip(tester, 'Send');
      expect(find.text('Good idea'), findsOne);
      expect(find.text('Reply to Jonas L.'), findsNothing);
      final comments = await provider.comments(_id);
      expect(comments.last.replyTo, 'sleep');

      await tester.tap(find.byTooltip('Edit your comment').at(1));
      await tester.pumpAndSettle();
      expect(find.text('Edit your comment'), findsOne);
      await write(tester, 'A very good idea');
      await tapTip(tester, 'Save');
      expect(find.text('A very good idea'), findsOne);
      expect(find.text('Good idea'), findsNothing);

      // A change that fails can be forgotten.
      provider.sendFailure = _offline;
      await tester.tap(find.byTooltip('Edit your comment').at(1));
      await tester.pumpAndSettle();
      await write(tester, 'Another text');
      await tapTip(tester, 'Save');
      expect(find.text('Another text'), findsOne);
      await tapText(tester, 'Discard');
      expect(find.text('A very good idea'), findsOne);
    });

    testWidgets('unsent text is kept until it is cancelled', (tester) async {
      await open(tester, tab: 'Comments 5');
      await write(tester, 'Half a thought');
      await tapTip(tester, 'Back');
      await tapText(tester, 'Retry failed webhooks');
      await tapText(tester, 'Comments 5');
      expect(find.text('Half a thought'), findsOne);

      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      expect(find.text('Half a thought'), findsNothing);
      await write(tester, 'Half a reply');
      await tapText(tester, 'Cancel');
      expect(find.text('Half a thought'), findsOne);
      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      expect(find.text('Half a reply'), findsNothing);
    });

    testWidgets('deleting waits for Undo', (tester) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Delete your comment');
      expect(find.textContaining('Agreed, the last wait'), findsNothing);
      expect(find.text('Comments 4'), findsOne);
      await tapText(tester, 'Undo');
      expect(find.textContaining('Agreed, the last wait'), findsOne);
      await waitForMessage(tester);
      expect(provider.sent, isEmpty);

      await tapTip(tester, 'Delete your comment');
      expect(provider.sent, isEmpty);
      // Goes on after leaving the screen.
      await tapTip(tester, 'Back');
      await waitForMessage(tester);
      expect(provider.sent, ['delete sleep-3']);
      await tapText(tester, 'Retry failed webhooks');
      expect(find.text('Comments 4'), findsOne);
    });

    testWidgets('deleting is sent when the app is left', (tester) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Delete your comment');
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.idle();
      expect(provider.sent, ['delete sleep-3']);
      for (final state in [
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      await tester.pumpAndSettle();
      expect(find.text('Undo'), findsNothing);
      expect(provider.sent, hasLength(1));
    });

    testWidgets('one that could not be deleted comes back', (tester) async {
      await open(tester, tab: 'Comments 5');
      provider.sendFailure = _offline;
      await tapTip(tester, 'Delete your comment');
      await waitForMessage(tester);
      expect(find.textContaining('Agreed, the last wait'), findsOne);
      expect(find.text(GitFailure.offline.message), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('an error can be tried again', (tester) async {
      await open(tester, tab: 'Comments 5');
      provider.nextFailure = GitFailure.rateLimited;
      await pullDown(tester, find.byType(ListView).last);
      expect(find.text(GitFailure.rateLimited.message), findsOne);
      expect(find.text('backoff.ts:16'), findsOne);
      // The code says so as well.
      await tapText(tester, 'backoff.ts:16');
      expect(find.text('The comments could not load.'), findsOne);
      await tapText(tester, 'Try again');
      expect(find.text('The comments could not load.'), findsNothing);
      expect(find.textContaining('Please add some jitter'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('outdated and deleted ones say so', (tester) async {
      await open(
        tester,
        tab: 'Comments 5',
        pullRequest: 'Lock ledger rows during month-end',
      );
      expect(find.text('This comment was deleted.'), findsOne);
      expect(find.text('lock.ts'), findsOne);
      await tester.dragUntilVisible(
        find.textContaining('Outdated'),
        find.byType(ListView).last,
        const Offset(0, -100),
      );
      expect(find.textContaining('Outdated'), findsOne);

      // The file shows the others, wherever their lines are.
      await tapText(tester, 'Files');
      await tester.tap(fileRow('lock.ts'));
      await tester.pumpAndSettle();
      expect(find.text('Whole file'), findsOne);
      expect(
        find.descendant(
          of: find.byType(CodeView),
          matching: find.text('Nice!', skipOffstage: false),
        ),
        findsNothing,
      );
    });

    testWidgets('are not outdated only because the files failed', (
      tester,
    ) async {
      await open(
        tester,
        tab: 'Comments 5',
        prepare: () async => provider.failsFiles = true,
      );
      expect(find.text('backoff.ts:16'), findsOne);
      expect(find.textContaining('Outdated'), findsNothing);
      final line = find.text('await sleep(backoff(i));');
      expect(line, findsNothing);
      provider.failsFiles = false;
      await pullDown(tester, find.byType(ListView).last);
      expect(line, findsOne);
    });

    testWidgets('one that is being changed has no other buttons', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Edit your comment');
      expect(find.textContaining('editing…'), findsOne);
      expect(find.byTooltip('Edit your comment'), findsOne);
      expect(find.byTooltip('Delete your comment'), findsOne);
      await tapText(tester, 'Cancel');
      expect(find.byTooltip('Delete your comment'), findsExactly(2));

      provider.sendFailure = _offline;
      await write(tester, 'Hello');
      await tapTip(tester, 'Send');
      await tester.tap(find.widgetWithText(TextButton, 'Edit'));
      await tester.pumpAndSettle();
      expect(find.text('Try again'), findsNothing);
      expect(find.text('Discard'), findsNothing);
    });

    testWidgets('writing ends when the comment is deleted elsewhere', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Edit your comment');
      expect(find.text('Edit your comment'), findsOne);
      await provider.deleteComment(_id, 'sleep-3');
      await pullDown(tester, find.byType(ListView).last);
      expect(find.text('Edit your comment'), findsNothing);
    });

    testWidgets('writing also ends when that happens behind another tab', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Edit your comment');
      await tapText(tester, 'Overview');
      await provider.deleteComment(_id, 'sleep-3');
      await pullDown(tester, find.byType(ListView).first);
      await tapText(tester, 'Comments 4');
      expect(find.text('Edit your comment'), findsNothing);
    });

    testWidgets('a change to one that is gone is not lost', (tester) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Edit your comment');
      await write(tester, 'My new text');
      await provider.deleteComment(_id, 'sleep-3');
      await pullDown(tester, find.byType(ListView).last);
      await tapTip(tester, 'Save');
      await pullDown(tester, find.byType(ListView).last);
      expect(find.text('My new text'), findsOne);
      expect(find.text(GitFailure.notFound.message), findsOne);
      await tapText(tester, 'Discard');
      expect(find.text('My new text'), findsNothing);
    });

    testWidgets('two taps send once', (tester) async {
      await open(tester, tab: 'Comments 5');
      await write(tester, 'Hello');
      await tapTwice(tester, find.byTooltip('Send'));
      expect(provider.sent, ['add Hello']);
      provider.sendFailure = _offline;
      await write(tester, 'Again');
      await tapTip(tester, 'Send');
      provider.sendFailure = null;
      provider.sent.clear();
      await tapTwice(tester, find.text('Try again'));
      expect(provider.sent, ['add Again']);
    });

    testWidgets('changing the last one of a long thread stays there', (
      tester,
    ) async {
      await open(
        tester,
        tab: 'Comments 30',
        prepare: () async {
          for (var i = 0; i < 25; i++) {
            await provider.addComment(
              _id,
              'Reply $i. ' * 12,
              replyTo: 'jitter',
            );
          }
        },
      );
      final last = find.descendant(
        of: find.byType(ListView).last,
        matching: find.textContaining('Reply 24.'),
      );
      await tester.dragUntilVisible(
        last,
        find.byType(ListView).last,
        const Offset(0, -200),
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -150));
      await tester.pumpAndSettle();
      final before = tester.getRect(last).top;
      final edits = find.byTooltip('Edit your comment');
      final above = [
        for (var i = 0; i < edits.evaluate().length; i++)
          tester.getCenter(edits.at(i)),
      ].lastWhere((center) => center.dy < before);
      await tester.tapAt(above);
      await tester.pumpAndSettle();
      expect(find.textContaining('editing…'), findsOne);
      expect(tester.getRect(last).top, closeTo(before, 20));
    });

    testWidgets('the answered one stays above the keyboard', (tester) async {
      await open(tester, tab: 'Comments 5');
      await tester.tap(find.text('Reply').last);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 420);
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThan(844 - 420));
      final reply = tester.getRect(find.text('Reply').last);
      expect(reply.top, greaterThan(40));
      expect(reply.bottom, lessThan(field.top));
    });

    testWidgets('a new one shows although the list was scrolled', (
      tester,
    ) async {
      await open(
        tester,
        tab: 'Comments 30',
        prepare: () async {
          for (var i = 0; i < 25; i++) {
            await provider.addComment(_id, 'General $i');
          }
        },
      );
      await tester.drag(find.byType(ListView).last, const Offset(0, -900));
      await tester.pumpAndSettle();
      expect(find.text('General 24'), findsNothing);
      provider.gate = Completer();
      await write(tester, 'The newest');
      await tapTip(tester, 'Send');
      expect(find.text('The newest').hitTestable(), findsOne);
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('The newest').hitTestable(), findsOne);
      expect(find.text('General 24'), findsOne);
    });

    testWidgets('resolved ones are folded at the end', (tester) async {
      await open(tester, tab: 'Comments 5');
      expect(find.textContaining('Resolved'), findsNothing);
      provider.gate = Completer();
      await tapTip(tester, 'Resolve');
      // At once, and a second tap does nothing.
      expect(find.text('Resolved 1'), findsOne);
      final folded = find.textContaining('Jonas L.: This also waits 16 s');
      expect(
        tester.getTopLeft(folded).dy,
        greaterThan(tester.getTopLeft(find.text('Resolved 1')).dy),
      );
      expect(
        tester.getTopLeft(find.text('Resolved 1')).dy,
        greaterThan(tester.getTopLeft(find.text('backoff.ts:16')).dy),
      );
      expect(find.textContaining('Good catch'), findsNothing);
      await tester.tap(folded);
      await tester.pumpAndSettle();
      expect(find.textContaining('Good catch'), findsOne);
      expect(
        tester
            .widget<TextButton>(find.widgetWithText(TextButton, 'Reopen'))
            .onPressed,
        isNull,
      );
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(provider.sent, ['resolve sleep']);
      expect(find.text('Comments 5'), findsOne);

      // Folds, opens, and goes back to the others.
      await tester.tap(find.text('Resolved'));
      await tester.pumpAndSettle();
      expect(find.text('Reopen'), findsNothing);
      await tester.tap(folded);
      await tester.pumpAndSettle();
      await tapText(tester, 'Reopen');
      expect(provider.sent.last, 'reopen sleep');
      expect(find.textContaining('Resolved'), findsNothing);
      // It does not stay open for the next time.
      await tapTip(tester, 'Resolve');
      expect(find.textContaining('Good catch'), findsNothing);
    });

    testWidgets('resolving that fails is taken back', (tester) async {
      await open(tester, tab: 'Comments 5');
      provider.sendFailure = _offline;
      await tapTip(tester, 'Resolve');
      expect(find.text(GitFailure.offline.message), findsOne);
      expect(find.textContaining('Resolved'), findsNothing);
      expect(find.textContaining('Good catch'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('an unsent answer stays in sight in a resolved thread', (
      tester,
    ) async {
      await open(
        tester,
        tab: 'Comments 45',
        prepare: () async {
          for (var i = 0; i < 40; i++) {
            final comment = await provider.addComment(_id, 'Done $i');
            await provider.setResolved(_id, comment.id, isResolved: true);
          }
          provider.sent.clear();
        },
      );
      final list = find.byType(ListView).last;
      final oldest = find.textContaining('Done 0');
      await tester.dragUntilVisible(oldest, list, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(oldest);
      await tester.pumpAndSettle();
      await tester.drag(list, const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reply').last);
      await tester.pumpAndSettle();

      provider
        ..gate = Completer()
        ..sendFailure = _offline;
      await write(tester, 'Not sent yet');
      await tapTip(tester, 'Send');
      expect(find.text('Not sent yet').hitTestable(), findsOne);
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Not sent yet').hitTestable(), findsOne);
      expect(find.text('Reopen'), findsOne);

      provider.sendFailure = null;
      await tapText(tester, 'Try again');
      expect(provider.sent, ['add Not sent yet', 'add Not sent yet']);
      // Now it is among the resolved ones, and open as the user left it.
      expect(
        tester.getTopLeft(find.text('Reopen')).dy,
        greaterThan(tester.getTopLeft(find.text('Resolved 40')).dy),
      );
    });

    testWidgets('one that the user writes about cannot be resolved', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      expect(find.byTooltip('Resolve'), findsExactly(3));
      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Resolve'), findsExactly(2));
      await tapText(tester, 'Cancel');
      expect(find.byTooltip('Resolve'), findsExactly(3));
      await tapTip(tester, 'Edit your comment');
      expect(find.byTooltip('Resolve'), findsExactly(2));
    });

    testWidgets('two taps resolve one', (tester) async {
      await open(tester, tab: 'Comments 5');
      final at = tester.getCenter(find.byTooltip('Resolve').first);
      provider.gate = Completer();
      await tester.tapAt(at);
      await tester.pump(const Duration(milliseconds: 150));
      // The next thread is there now.
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(provider.sent, ['resolve sleep']);
      await tester.tapAt(at);
      await tester.pumpAndSettle();
      expect(provider.sent, ['resolve sleep', 'resolve timeout']);
    });

    testWidgets('resolving stays when an older answer comes later', (
      tester,
    ) async {
      await open(tester, tab: 'Comments 5');
      final container = ProviderScope.containerOf(
        tester.element(find.byType(PullRequestScreen)),
      );
      final timeout = (await provider.comments(
        _id,
      )).firstWhere((each) => each.id == 'timeout');
      provider.lateAnswer = Completer();
      container
          .read(pendingCommentsProvider(_id).notifier)
          .edit(timeout, 'And one for an error?');
      await tester.pumpAndSettle();
      await container
          .read(resolvingProvider(_id).notifier)
          .setResolved('timeout', isResolved: true);
      provider.lateAnswer!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Resolved 1'), findsOne);
      expect(find.textContaining('And one for an error?'), findsOne);
    });

    testWidgets('resolving that fails does not end Undo', (tester) async {
      await open(tester, tab: 'Comments 5');
      await tapTip(tester, 'Delete your comment');
      provider.sendFailure = _offline;
      await tapTip(tester, 'Resolve');
      expect(provider.sent, ['resolve timeout']);
      await tapText(tester, 'Undo');
      expect(find.text(GitFailure.offline.message), findsOne);
      await waitForMessage(tester);
      expect(provider.sent, ['resolve timeout']);
    });

    testWidgets('an empty list tells how to start', (tester) async {
      await open(
        tester,
        tab: 'Comments 0',
        pullRequest: 'Upgrade Postgres driver',
      );
      expect(find.textContaining('No comments yet'), findsOne);
    });
  });

  group('comments in the code', () {
    Future<void> openFile(
      WidgetTester tester,
      String file, {
      Size size = portrait,
      Future<void> Function()? prepare,
    }) async {
      await open(tester, tab: 'Files 7', size: size, prepare: prepare);
      await tester.ensureVisible(fileRow(file));
      await tester.pumpAndSettle();
      await tester.tap(fileRow(file));
      await tester.pumpAndSettle();
    }

    testWidgets('resolved ones are one line that can be opened', (
      tester,
    ) async {
      await openFile(tester, 'deliver.ts');
      final row = code(tester).comments.keys.single;
      expect(code(tester).comments, {row: false});
      await tester.drag(find.byType(CodeView), const Offset(0, -200));
      await tester.pumpAndSettle();
      await tapTip(tester, 'Resolve');
      expect(provider.sent, ['resolve sleep']);
      expect(code(tester).comments, {row: true});
      final folded = find.textContaining('Jonas L.: This also waits 16 s');
      expect(folded, findsOne);
      expect(find.text('Reply'), findsNothing);

      // It is open when the reader comes for it.
      await tapTip(tester, 'Back');
      await tapText(tester, 'Comments 5');
      await tester.tap(folded);
      await tester.pumpAndSettle();
      await tapText(tester, 'deliver.ts:20');
      expect(find.byType(FileViewerScreen), findsOne);
      expect(find.text('Reopen'), findsOne);
      expect(find.text('2 replies'), findsOne);
      await tester.tap(find.text('Resolved'));
      await tester.pumpAndSettle();
      expect(find.text('Reopen'), findsNothing);
      expect(folded, findsOne);
    });

    testWidgets('tapping a line number adds one', (tester) async {
      await openFile(tester, 'deliver.ts');
      final view = tester.state<CodeViewState>(find.byType(CodeView));
      final corner = tester.getTopLeft(find.byType(CodeView));
      // Row 5 is line 5. Tapping the code itself does nothing.
      await tester.tapAt(corner + const Offset(120, 80 + 5.5 * 20));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tester.tapAt(corner + const Offset(12, 80 + 5.5 * 20));
      await tester.pumpAndSettle();
      expect(find.text('Comment on line 5'), findsOne);
      expect(code(tester).focus, (5, 5));

      await write(tester, 'Why is this empty?');
      await tapTip(tester, 'Send');
      expect(find.text('Why is this empty?'), findsOne);
      expect(code(tester).focus, isNull);
      expect(code(tester).insets.keys, contains(5));
      expect(view.mounted, isTrue);
      final added = (await provider.comments(_id)).last;
      expect(added.place, (
        path: 'src/webhooks/deliver.ts',
        lines: (side: FileSide.now, first: 5, last: 5),
      ));
    });

    testWidgets('a removed line has its old number', (tester) async {
      await openFile(tester, 'deliver.ts');
      final corner = tester.getTopLeft(find.byType(CodeView));
      await tester.tapAt(corner + const Offset(12, 80 + 10));
      await tester.pumpAndSettle();
      expect(find.text('Comment on old line 1'), findsOne);
      await tapText(tester, 'Cancel');
      expect(find.byType(TextField), findsNothing);
      expect(provider.sent, isEmpty);
    });

    testWidgets('stay in sight above the keyboard', (tester) async {
      await openFile(tester, 'deliver.ts');
      await tapText(tester, 'Reply');
      expect(find.text('Reply to Jonas L.'), findsOne);
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      final field = tester.getRect(find.byType(TextField));
      expect(field.bottom, lessThan(844 - 340));
      expect(
        tester.getRect(find.textContaining('This also waits')).bottom,
        lessThan(field.top),
      );
      await write(tester, 'Me too');
      await tapTip(tester, 'Send');
      // The replies open to show it.
      expect(find.text('Me too', skipOffstage: false), findsOne);
    });

    testWidgets('the answered one stays in sight among several', (
      tester,
    ) async {
      await openFile(
        tester,
        'deliver.ts',
        prepare: () async {
          for (var i = 0; i < 4; i++) {
            await provider.addComment(
              _id,
              'Another one. ' * 30,
              place: (
                path: 'src/webhooks/deliver.ts',
                lines: (side: FileSide.now, first: 20, last: 20),
              ),
            );
          }
        },
      );
      final answered = find.textContaining('This also waits');
      void expectInSight(double height) {
        final rect = tester.getRect(answered);
        expect(rect.top, greaterThan(40));
        expect(
          rect.bottom,
          lessThan(tester.getRect(find.byType(TextField)).top),
        );
        expect(tester.getRect(find.byType(TextField)).bottom, lessThan(height));
      }

      await tapText(tester, 'Reply');
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      expectInSight(844 - 340);

      // Also after turning the phone.
      tester.view.physicalSize = landscape;
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      expectInSight(390 - 180);
    });

    testWidgets('answering scrolls no further than needed', (tester) async {
      await openFile(
        tester,
        'deliver.ts',
        prepare: () => provider.addComment(
          _id,
          'Tall one. ' * 60,
          place: (
            path: 'src/webhooks/deliver.ts',
            lines: (side: FileSide.now, first: 20, last: 20),
          ),
        ),
      );
      final tall = find.textContaining('Tall one.');
      expect(tester.getRect(tall).bottom, greaterThan(800));
      await tester.tap(find.text('Reply').last);
      await tester.pumpAndSettle();
      expect(
        tester.getRect(tall).bottom,
        closeTo(tester.getRect(find.byType(CodeView)).bottom, 20),
      );
    });

    testWidgets('turning the phone keeps the answered one in sight', (
      tester,
    ) async {
      await openFile(
        tester,
        'deliver.ts',
        prepare: () async {
          for (final line in [2, 4, 6, 8]) {
            await provider.addComment(
              _id,
              'Above $line. ' * 40,
              place: (
                path: 'src/webhooks/deliver.ts',
                lines: (side: FileSide.now, first: line, last: line),
              ),
            );
          }
        },
      );
      final answered = find.textContaining('This also waits');
      await Scrollable.ensureVisible(
        tester.element(
          find.textContaining('This also waits', skipOffstage: false),
        ),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      await tester.tapAt(Offset(340, tester.getRect(answered).top - 14));
      await tester.pumpAndSettle();
      expect(find.text('Reply to Jonas L.'), findsOne);
      tester.view.viewInsets = const FakeViewPadding(bottom: 340);
      await tester.pumpAndSettle();
      tester.view.physicalSize = landscape;
      tester.view.viewInsets = const FakeViewPadding(bottom: 180);
      await tester.pumpAndSettle();
      final rect = tester.getRect(answered);
      expect(rect.top, greaterThan(0));
      expect(
        rect.bottom,
        lessThan(tester.getRect(find.byType(CodeView)).bottom),
      );
    });

    testWidgets('the code stays in place when they arrive late', (
      tester,
    ) async {
      final gate = Completer<void>();
      await openFile(
        tester,
        'deliver.ts',
        size: const Size(390, 520),
        prepare: () async {
          await provider.addComment(
            _id,
            'Above. ' * 60,
            place: (
              path: 'src/webhooks/deliver.ts',
              lines: (side: FileSide.now, first: 4, last: 4),
            ),
          );
          provider.commentsGate = gate;
        },
      );
      await tester.drag(find.byType(CodeView), const Offset(0, -170));
      await tester.pumpAndSettle();
      final line = find.bySemanticsLabel(RegExp('await sleep'));
      final before = tester.getRect(line).top;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('This also waits'), findsOne);
      expect(tester.getRect(line).top, closeTo(before, 1));
    });

    testWidgets('late ones beside hidden lines do not move it either', (
      tester,
    ) async {
      final gate = Completer<void>();
      await openFile(
        tester,
        'deliver.test.ts',
        size: const Size(390, 520),
        prepare: () async {
          // Line 26 is the last one before hidden lines, and 30 is hidden.
          for (final line in [26, 30]) {
            await provider.addComment(
              _id,
              'Above. ' * 60,
              place: (
                path: 'test/webhooks/deliver.test.ts',
                lines: (side: FileSide.now, first: line, last: line),
              ),
            );
          }
          provider.commentsGate = gate;
        },
      );
      final rows = code(tester).insets.keys.toList();
      await tester.drag(find.byType(CodeView), const Offset(0, -500));
      await tester.pumpAndSettle();
      final line = find.bySemanticsLabel(RegExp(r'check7\('));
      final before = tester.getRect(line).top;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.textContaining('Above.', skipOffstage: false), findsWidgets);
      expect(code(tester).insets.keys, unorderedEquals(rows));
      expect(tester.getRect(line).top, closeTo(before, 1));
    });

    testWidgets('a reply that was not sent cannot be hidden', (tester) async {
      await openFile(tester, 'deliver.ts');
      await tapText(tester, '2 replies');
      expect(find.text('Hide'), findsOne);
      provider.sendFailure = _offline;
      await tapText(tester, 'Reply');
      await write(tester, 'Me too');
      await tapTip(tester, 'Send');
      expect(find.text('Me too', skipOffstage: false), findsOne);
      expect(find.text('Hide', skipOffstage: false), findsNothing);
    });

    testWidgets('the file opens at one on a hidden line', (tester) async {
      await open(
        tester,
        tab: 'Comments 6',
        size: landscape,
        prepare: () => provider.addComment(
          _id,
          'On a hidden line',
          place: (
            path: 'src/webhooks/deliver.ts',
            lines: (side: FileSide.now, first: 30, last: 30),
          ),
        ),
      );
      await tester.dragUntilVisible(
        find.text('deliver.ts:30'),
        find.byType(ListView).last,
        const Offset(0, -100),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'deliver.ts:30');
      final rect = tester.getRect(find.text('On a hidden line'));
      expect(rect.top, greaterThan(40));
      expect(rect.bottom, lessThan(390));
    });

    testWidgets('are there in every layout, also on hidden lines', (
      tester,
    ) async {
      await openFile(
        tester,
        'deliver.ts',
        size: landscape,
        // Line 30 is hidden in the diff.
        prepare: () => provider.addComment(
          _id,
          'On a hidden line',
          place: (
            path: 'src/webhooks/deliver.ts',
            lines: (side: FileSide.now, first: 30, last: 30),
          ),
        ),
      );
      expect(code(tester).oldLines, isNotNull);
      final jonas = find.textContaining('This also waits', skipOffstage: false);
      final hidden = find.text('On a hidden line', skipOffstage: false);
      final label = find.text('Line 30', skipOffstage: false);
      expect([jonas, hidden, label], everyElement(findsOne));
      await tapText(tester, 'Full file');
      expect([jonas, hidden], everyElement(findsOne));
      expect(label, findsNothing);
      expect(code(tester).insets.keys, [19, 29]);
    });

    testWidgets('going to another file ends writing, and keeps the text', (
      tester,
    ) async {
      await openFile(tester, 'deliver.ts');
      await tapText(tester, 'Reply');
      await write(tester, 'Later');
      tester.state<NavigatorState>(find.byType(Navigator).last).pop();
      await tester.pumpAndSettle();
      await tester.tap(fileRow('deliver.ts'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);
      await tapText(tester, 'Reply');
      expect(find.text('Later'), findsOne);
    });
  });

  for (final (name, size, scale) in [
    ('small', const Size(320, 568), 1.0),
    ('small sideways', const Size(568, 320), 1.0),
    ('large text', portrait, 2.0),
    ('large text sideways', landscape, 2.0),
  ]) {
    testWidgets('everything fits: $name', (tester) async {
      provider = _Provider();
      await openApp(tester, provider: provider, size: size, textScale: scale);
      Future<void> show(Finder what) async {
        await tester.dragUntilVisible(
          what,
          find.byType(Scrollable).last,
          const Offset(0, -60),
        );
        await tester.pumpAndSettle();
      }

      await show(find.textContaining('Lock ledger rows'));
      await tapText(tester, 'Lock ledger rows');
      await tapText(tester, 'Decline');
      await show(find.text('Keep it open'));
      await tapText(tester, 'Keep it open');
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Merge into main');
      await tapTip(tester, 'Back');
      await tapTip(tester, 'Edit title and description');
      await tapTip(tester, 'Back');

      await tapText(tester, 'Comments');
      provider.sendFailure = _offline;
      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.5);
      await write(tester, 'A reply that will not be sent. ' * 5);
      await tester.pumpAndSettle();
      await tapTip(tester, 'Send');
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      // Outdated ones cannot be opened.
      final current = find.textContaining(RegExp(r'^lock\.ts:[\d–]+$'));
      await tester.dragUntilVisible(
        current,
        find.byType(ListView).last,
        const Offset(0, -60),
      );
      await tester.pumpAndSettle();
      // From under the toolbar.
      await tester.drag(find.byType(ListView).last, const Offset(0, 120));
      await tester.pumpAndSettle();
      await tester.tap(current.first);
      await tester.pumpAndSettle();
      expect(find.byType(FileViewerScreen), findsOne);
      await tester.tap(find.text('Reply').first);
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: size.height * 0.5);
      await tester.pumpAndSettle();
    });
  }

  group('approving', () {
    testWidgets('changes at once, and back when it fails', (tester) async {
      await open(tester);
      expect(find.text('1 of 2 approvals'), findsOne);
      provider.gate = Completer();
      await approve(tester);
      expect(find.text('2 of 2 approvals'), findsOne);
      // A second tap waits for the first one.
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pump();
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(provider.sent, ['approve true']);
      expect(find.text('2 of 2 approvals'), findsOne);
      expect((await provider.pullRequest(_id)).isApprovedByMe, isTrue);

      provider.sendFailure = _offline;
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pumpAndSettle();
      expect(find.text('2 of 2 approvals'), findsOne);
      expect(
        find.text(
          'billing-api #482 is still approved. ${GitFailure.offline.message}',
        ),
        findsOne,
      );
      await waitForMessage(tester);

      provider.sendFailure = null;
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 approvals'), findsOne);
    });

    testWidgets('a lost answer is no failure', (tester) async {
      await open(tester);
      provider.losesAnswers = true;
      await approve(tester);
      expect(find.text('2 of 2 approvals'), findsOne);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a failure goes back to what was sent before it', (
      tester,
    ) async {
      await open(tester);
      // It is sent, but the pull request cannot load again after that.
      provider.gate = Completer();
      await approve(tester);
      provider.failsDetails = true;
      provider.gate!.complete();
      await tester.pumpAndSettle();
      provider.sendFailure = _offline;
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pumpAndSettle();
      expect(find.textContaining('is still approved'), findsOne);
      expect(find.widgetWithText(TextButton, 'Approved'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('new commits have to be seen first', (tester) async {
      await open(tester);
      provider.pushed = 'pushed';
      await approve(tester);
      expect(find.textContaining('There are new commits.'), findsOne);
      expect(find.text('Approve'), findsOne);
      expect(provider.sent, isEmpty);
      await waitForMessage(tester);
      // They have loaded meanwhile.
      await approve(tester);
      expect(provider.sent, ['approve true']);
      // Taking it back is always right.
      provider.pushed = 'pushed again';
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pumpAndSettle();
      expect(provider.sent.last, 'approve false');
      // The app has loaded them, but nobody told the user.
      await approve(tester);
      expect(find.textContaining('There are new commits.'), findsOne);
      expect(provider.sent.last, 'approve false');
      await waitForMessage(tester);
    });

    testWidgets('new commits are told also after a check that failed', (
      tester,
    ) async {
      await open(tester);
      provider
        ..pushed = 'pushed'
        ..failsNextDetails = 2;
      await approve(tester);
      expect(find.textContaining('No connection.'), findsOne);
      await waitForMessage(tester);
      await approve(tester);
      expect(find.textContaining('There are new commits.'), findsOne);
      expect(provider.sent, isEmpty);
      await waitForMessage(tester);
    });

    testWidgets('new commits count as seen after refreshing', (tester) async {
      await open(tester);
      provider.pushed = 'pushed';
      await pullDown(tester, find.byType(ListView).first);
      await approve(tester);
      expect(provider.sent, ['approve true']);
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pumpAndSettle();
      provider.pushed = 'pushed again';
      await tapText(tester, 'Files 7');
      await pullDown(tester, find.byType(ListView).last);
      await tapText(tester, 'Overview');
      await approve(tester);
      expect(provider.sent.last, 'approve true');
    });

    testWidgets('a failure shows on any screen', (tester) async {
      await open(tester);
      provider
        ..gate = Completer()
        ..sendFailure = _offline;
      await approve(tester);
      await tapTip(tester, 'Back');
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(
        find.textContaining('billing-api #482 was not approved.'),
        findsOne,
      );
      await waitForMessage(tester);
    });

    testWidgets('says whether it is on, and what fields are for', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      Matcher button({required bool isOn}) => isSemantics(
        label: isOn ? 'Approved' : 'Approve',
        isButton: true,
        hasToggledState: true,
        isToggled: isOn,
        hasTapAction: true,
      );
      expect(tester.getSemantics(find.text('Approve')), button(isOn: false));
      await approve(tester);
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, 'Approved')),
        button(isOn: true),
      );
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      expect(
        tester.getSemantics(find.byType(EditableText)).label,
        contains('Commit message'),
      );
      semantics.dispose();
    });

    testWidgets('works without having been asked', (tester) async {
      await open(tester);
      await tapTip(tester, 'Back');
      await tapText(tester, 'All open');
      await tester.dragUntilVisible(
        find.textContaining('Split settings page'),
        find.byType(ListView),
        const Offset(0, -200),
      );
      await tester.pumpAndSettle();
      await tapText(tester, 'Split settings page');
      expect(find.text('You'), findsNothing);
      await approve(tester);
      expect(find.text('You'), findsOne);
      // A draft cannot be merged.
      await tapText(tester, 'Mark as ready');
      // The history of the branch has the real name.
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Milda E.'), findsOne);
      await tapTip(tester, 'Back');
      await tester.tap(find.widgetWithText(TextButton, 'Approved'));
      await tester.pumpAndSettle();
      expect(find.text('You'), findsNothing);
    });
  });

  group('declining', () {
    testWidgets('posts the reason first, and closes the pull request', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Decline');
      await tapText(tester, 'Keep it open');
      expect(provider.sent, isEmpty);

      await tapText(tester, 'Decline');
      await write(tester, 'We use a queue now.');
      await tapText(tester, 'Decline pull request');
      expect(provider.sent, ['add We use a queue now.', 'decline']);
      expect(find.textContaining('· Declined', findRichText: true), findsOne);
      expect(find.text('Comments 6'), findsOne);
      expect(find.text('Merge'), findsNothing);
      expect(find.byTooltip('Edit title and description'), findsNothing);
      await waitForMessage(tester);

      await tapTip(tester, 'Back');
      expect(find.textContaining('Retry failed webhooks'), findsNothing);
    });

    testWidgets('happens once for two taps, also when answers get lost', (
      tester,
    ) async {
      await open(tester);
      await tapText(tester, 'Decline');
      await write(tester, 'No.');
      // Closing the question keeps the reason.
      await tapText(tester, 'Keep it open');
      await tapText(tester, 'Decline');
      expect(find.text('No.'), findsOne);
      provider.losesAnswers = true;
      await tapTwice(tester, find.text('Decline pull request'));
      expect(provider.sent, ['add No.', 'decline']);
      expect(find.textContaining('· Declined', findRichText: true), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('posts the reason only once', (tester) async {
      await open(tester);
      await tapText(tester, 'Decline');
      await write(tester, 'No.');
      provider.sendFailure = _offline;
      await tapText(tester, 'Decline pull request');
      // Without the reason, nothing is declined.
      expect(provider.sent, ['add No.']);
      expect(find.text(GitFailure.offline.message), findsOne);

      provider.sendFailure = null;
      provider.nextFailure = GitFailure.offline;
      await tapText(tester, 'Decline pull request');
      expect(find.text(GitFailure.offline.message), findsOne);
      // Also after leaving the pull request.
      await tapText(tester, 'Keep it open');
      await tapTip(tester, 'Back');
      await tapText(tester, 'Retry failed webhooks');
      await tapText(tester, 'Decline');
      expect(find.text('No.'), findsOne);
      await tapText(tester, 'Decline pull request');
      expect(find.textContaining('· Declined', findRichText: true), findsOne);
      expect(
        (await provider.comments(_id)).where((c) => c.text == 'No.'),
        hasLength(1),
      );
      await waitForMessage(tester);
    });
  });

  group('merging', () {
    testWidgets('sends the choices', (tester) async {
      await open(tester);
      await approve(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      expect(find.text('2 approvals'), findsOne);
      expect(find.text('Build passed'), findsOne);
      expect(find.text('No conflicts'), findsOne);
      expect(find.textContaining('Approved by: Jonas L., Milda E.'), findsOne);
      await tapText(tester, 'Fast-forward');
      // That makes no commit to describe.
      expect(find.byType(TextField), findsNothing);
      await tapText(tester, 'Merge commit');
      await write(tester, 'Retry webhooks');
      await tapText(tester, 'Delete the source branch');
      await tapText(tester, 'Merge into main');
      expect(provider.choices, (
        strategy: MergeStrategy.mergeCommit,
        message: 'Retry webhooks',
        deletesSourceBranch: false,
      ));
      expect(find.byType(MergeScreen), findsNothing);
      expect(find.textContaining('· Merged', findRichText: true), findsOne);
      expect(find.text('Merged into main.'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('waits for the approval, and happens once for two taps', (
      tester,
    ) async {
      await open(tester);
      final gate = provider.gate = Completer();
      await approve(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      // The site does not know about the approval yet.
      expect(find.textContaining('Approved by: Jonas L.'), findsOne);
      expect(find.textContaining('Milda E.'), findsNothing);
      await tester.tap(find.text('Merge into main'));
      await tester.tap(find.text('Merge into main'));
      await tester.pump();
      expect(provider.sent, ['approve true']);
      expect(find.textContaining('Approved by: Jonas L.'), findsOne);
      provider.gate = null;
      gate.complete();
      await tester.pumpAndSettle();
      expect(provider.sent, ['approve true', 'merge']);
      expect(find.text('Merged into main.'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('can end in a queue', (tester) async {
      await open(tester);
      provider.hasMergeQueue = true;
      await approve(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      await tapText(tester, 'Merge into main');
      expect(
        find.text('billing-api #482 is in the merge queue of main.'),
        findsOne,
      );
      expect(find.textContaining('· Merged', findRichText: true), findsNothing);
      await waitForMessage(tester);
    });

    testWidgets('a long refusal leaves the button in reach', (tester) async {
      await open(tester, size: landscape);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pumpAndSettle();
      provider.sendFailure = GitException(
        GitFailure.refused,
        'A rule of this branch does not allow it. ' * 20,
      );
      await tapText(tester, 'Merge into main');
      expect(find.textContaining('A rule of this branch'), findsOne);
      expect(
        tester.getRect(find.text('Merge into main')).bottom,
        lessThan(390 - 200),
      );
    });

    testWidgets('shows why the site refuses', (tester) async {
      await open(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      expect(find.text('1 of 2 approvals'), findsOne);
      await tapText(tester, 'Merge into main');
      expect(find.text('1 more approval is needed before merging.'), findsOne);
      expect(provider.sent, ['merge']);
      expect(find.byType(MergeScreen), findsOne);
    });

    testWidgets('new commits have to be seen first', (tester) async {
      await open(tester);
      await approve(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      provider
        ..pushed = 'pushed'
        ..failsNextDetails = 2;
      await tapText(tester, 'Merge into main');
      expect(find.text(GitFailure.offline.message), findsOne);
      await tapText(tester, 'Merge into main');
      expect(find.textContaining('There are new commits.'), findsOne);
      expect(find.byType(MergeScreen), findsOne);
      expect(provider.choices, isNull);
      await tapText(tester, 'Merge into main');
      expect(find.text('Merged into main.'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('looks what happened when the answer got lost', (tester) async {
      await open(tester);
      await approve(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      provider.losesAnswers = true;
      await tapText(tester, 'Merge into main');
      expect(find.text('Merged into main.'), findsOne);
      expect(find.byType(PullRequestScreen), findsOne);
      await waitForMessage(tester);
    });

    testWidgets('cannot be left while it is on its way', (tester) async {
      await open(tester);
      await approve(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      provider.gate = Completer();
      await tester.tap(find.text('Merge into main'));
      await tester.pump();
      await tester.binding.handlePopRoute();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(MergeScreen), findsOne);
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.byType(MergeScreen), findsNothing);
      await waitForMessage(tester);
    });
  });

  group('a draft', () {
    ActionButton mergeButton(WidgetTester tester) =>
        tester.widget(find.widgetWithText(ActionButton, 'Merge'));

    testWidgets('can be made and marked as ready', (tester) async {
      await open(tester);
      expect(mergeButton(tester).onPressed, isNotNull);
      provider.gate = Completer();
      await tapTwice(tester, find.text('Convert to draft'));
      expect(find.textContaining('· Draft'), findsNothing);
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(provider.sent, ['draft true']);
      expect(find.textContaining('· Draft'), findsOne);
      expect(find.text('Convert to draft'), findsNothing);
      // The Git site would refuse to merge it.
      expect(mergeButton(tester).onPressed, isNull);

      // The list knows it too.
      await tapTip(tester, 'Back');
      expect(find.text('Drafts 3'), findsOne);
      expect(find.text('Draft'), findsOne);
      await tapText(tester, 'Retry failed webhooks');

      await tapText(tester, 'Mark as ready');
      expect(provider.sent, ['draft true', 'draft false']);
      expect(find.textContaining('· Draft'), findsNothing);
      expect(find.text('Convert to draft'), findsOne);
      expect(mergeButton(tester).onPressed, isNotNull);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('leaves the list of drafts when it is ready', (tester) async {
      provider = _Provider();
      await openApp(tester, provider: provider);
      await tapText(tester, 'Drafts 2');
      await tapText(tester, 'Split settings page');
      await tapText(tester, 'Mark as ready');
      await tapTip(tester, 'Back');
      expect(find.text('Drafts 1'), findsOne);
      expect(find.text('Split settings page into sections'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('that could not be made is told', (tester) async {
      await open(tester);
      provider.sendFailure = const GitException(
        GitFailure.refused,
        'Only the author can do this.',
      );
      await tapText(tester, 'Convert to draft');
      expect(
        find.text(
          'billing-api #482 was not made a draft. Only the author can do this.',
        ),
        findsOne,
      );
      expect(find.text('Convert to draft'), findsOne);
      await waitForMessage(tester);

      // A lost answer is no failure.
      provider
        ..sendFailure = null
        ..losesAnswers = true;
      await tapText(tester, 'Convert to draft');
      expect(find.text('Mark as ready'), findsOne);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('is no failure when only the check after it fails', (
      tester,
    ) async {
      await open(tester);
      provider
        ..losesAnswers = true
        ..failsNextDetails = 1;
      await tapText(tester, 'Convert to draft');
      expect(find.text('Mark as ready'), findsOne);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('that cannot load again says so', (tester) async {
      await open(tester);
      provider.failsDetails = true;
      await tapText(tester, 'Convert to draft');
      expect(find.text('Latest version'), findsOne);
      expect(find.byType(SnackBar), findsNothing);
      provider.failsDetails = false;
      await tapText(tester, 'Could not load. Try again');
      expect(find.text('Mark as ready'), findsOne);
    });

    testWidgets('is made also when the user leaves', (tester) async {
      await open(tester);
      provider.gate = Completer();
      await tester.tap(find.text('Convert to draft'));
      await tester.pump();
      await tapTip(tester, 'Back');
      provider.gate!.complete();
      await tester.pumpAndSettle();
      expect(find.text('Drafts 3'), findsOne);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cannot be merged when it becomes one meanwhile', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.text('Merge'));
      await tester.pumpAndSettle();
      await provider.setDraft(_id, isDraft: true);
      ProviderScope.containerOf(
        tester.element(find.byType(MergeScreen)),
      ).invalidate(pullRequestProvider(_id));
      await tester.pumpAndSettle();
      expect(find.text('Draft'), findsOne);
      expect(find.text('Blocked by a merge rule'), findsNothing);
      final button = find.widgetWithText(ActionButton, 'Merge into main');
      expect(tester.widget<ActionButton>(button).onPressed, isNull);
    });

    testWidgets('has no button once it is closed', (tester) async {
      await open(tester);
      await provider.decline(_id);
      ProviderScope.containerOf(
        tester.element(find.byType(PullRequestScreen)),
      ).invalidate(pullRequestProvider(_id));
      await tester.pumpAndSettle();
      expect(find.textContaining('Declined'), findsOne);
      expect(find.text('Convert to draft'), findsNothing);
    });
  });

  group('editing title and description', () {
    Future<void> openEditor(WidgetTester tester) async {
      await open(tester);
      await tapTip(tester, 'Edit title and description');
    }

    Finder save() => find.widgetWithText(TextButton, 'Save');
    bool canSave(WidgetTester tester) =>
        tester.widget<TextButton>(save()).onPressed != null;

    testWidgets('saves both', (tester) async {
      await openEditor(tester);
      expect(canSave(tester), isFalse);
      await tester.enterText(find.byType(TextField).first, '  ');
      await tester.pump();
      expect(canSave(tester), isFalse);
      await tester.enterText(find.byType(TextField).first, 'Retry\nwebhooks');
      await write(tester, 'Now with *jitter*.');
      await tapTwice(tester, save());
      expect(provider.sent, ['edit pull request']);
      expect(find.byType(EditScreen), findsNothing);
      expect(find.text('Retry webhooks'), findsOne);
      expect(find.textContaining('Now with'), findsOne);
      await tapTip(tester, 'Back');
      expect(find.textContaining('Retry webhooks'), findsOne);
    });

    testWidgets('says when the new version could not load', (tester) async {
      await openEditor(tester);
      await tester.enterText(find.byType(TextField).first, 'New title');
      await tester.pump();
      final gate = provider.gate = Completer();
      await tester.tap(save());
      await tester.pump();
      provider.failsDetails = true;
      gate.complete();
      await tester.pumpAndSettle();
      expect(find.text('Latest version'), findsOne);
      provider.failsDetails = false;
      await tapText(tester, 'Could not load. Try again');
      expect(find.text('Latest version'), findsNothing);
      expect(find.text('New title'), findsOne);
    });

    testWidgets('asks before leaving with changes', (tester) async {
      await openEditor(tester);
      await write(tester, 'Something else');
      await tapTip(tester, 'Back');
      await tapText(tester, 'Go on writing');
      expect(find.text('Something else'), findsOne);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await tapText(tester, 'Discard');
      // The button of the dialog has the same word as its title.
      if (find.byType(AlertDialog).evaluate().isNotEmpty) {
        await tester.tap(find.text('Discard'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(EditScreen), findsNothing);
      expect(provider.sent, isEmpty);
      await tapTip(tester, 'Edit title and description');
      expect(find.text('Something else'), findsNothing);
      expect(canSave(tester), isFalse);
    });

    testWidgets('a failure keeps what was written', (tester) async {
      await openEditor(tester);
      await write(tester, 'Something else');
      provider.sendFailure = _offline;
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.text(GitFailure.offline.message), findsOne);
      expect(find.text('Something else'), findsOne);
      expect(canSave(tester), isTrue);
      await waitForMessage(tester);
    });

    testWidgets('trying again after a lost answer asks nothing', (
      tester,
    ) async {
      await openEditor(tester);
      await write(tester, 'Something else');
      provider.losesAnswers = true;
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.byType(EditScreen), findsOne);
      provider.losesAnswers = false;
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(EditScreen), findsNothing);
      expect(find.text('Something else'), findsOne);
      await waitForMessage(tester);
    });

    testWidgets("keeps somebody else's change to the other field", (
      tester,
    ) async {
      await openEditor(tester);
      await write(tester, 'Mine');
      final before = await provider.pullRequest(_id);
      await provider.editPullRequest(
        _id,
        title: 'Theirs',
        description: before.description,
      );
      await tester.tap(save());
      await tester.pumpAndSettle();
      expect(find.byType(EditScreen), findsNothing);
      final after = await provider.pullRequest(_id);
      expect((after.title, after.description), ('Theirs', 'Mine'));
    });

    testWidgets("asks what to do with somebody else's changes", (tester) async {
      await openEditor(tester);
      await write(tester, 'Mine');
      await provider.editPullRequest(_id, title: 'Theirs', description: 'Old');
      provider.sent.clear();
      await tester.tap(save());
      await tester.pumpAndSettle();
      await tapText(tester, 'Use theirs');
      expect(provider.sent, isEmpty);
      expect(find.text('Theirs'), findsOne);
      expect(canSave(tester), isFalse);

      await write(tester, 'Mine again');
      await provider.editPullRequest(_id, title: 'Theirs', description: 'New');
      await tester.tap(save());
      await tester.pumpAndSettle();
      await tapText(tester, 'Keep mine');
      expect(find.byType(EditScreen), findsNothing);
      expect((await provider.pullRequest(_id)).description, 'Mine again');
    });
  });
}
