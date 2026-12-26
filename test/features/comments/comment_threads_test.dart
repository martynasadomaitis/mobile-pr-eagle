import 'package:flutter_test/flutter_test.dart';
import 'package:pr_eagle/core/models.dart';
import 'package:pr_eagle/features/comments/comment_threads.dart';
import 'package:pr_eagle/features/comments/comments.dart';

Comment comment(String id, {String? replyTo, bool isDeleted = false}) =>
    Comment(
      id: id,
      author: const Person(id: 'a', name: 'A'),
      createdOn: DateTime(2026),
      text: 'Text $id',
      replyTo: replyTo,
      isDeleted: isDeleted,
    );

void main() {
  List<List<String>> threads(
    List<Comment> comments, [
    Map<String, PendingComment> pending = const {},
  ]) => [
    for (final thread in buildThreads(comments, pending))
      [
        for (final each in thread.all)
          each.comment.isDeleted ? '(deleted)' : each.comment.text,
      ],
  ];

  test('puts replies, and the replies to them, below the first comment', () {
    expect(
      threads([
        comment('1'),
        comment('2'),
        comment('1a', replyTo: '1'),
        comment('1b', replyTo: '1a'),
        // Its first comment did not come along.
        comment('3', replyTo: 'gone'),
      ]),
      [
        ['Text 1', 'Text 1a', 'Text 1b'],
        ['Text 2'],
        ['Text 3'],
      ],
    );
  });

  test('keeps a deleted comment only while it has replies', () {
    final all = [
      comment('1', isDeleted: true),
      comment('2', isDeleted: true),
      comment('1a', replyTo: '1', isDeleted: true),
      comment('1b', replyTo: '1a'),
    ];
    expect(threads(all), [
      ['(deleted)', 'Text 1b'],
    ]);
    expect(countComments(buildThreads(all, const {})), 1);
  });

  test('shows what the user is doing', () {
    PendingComment pending(PendingKind kind, Comment comment) =>
        PendingComment(kind, comment);
    final all = [comment('1'), comment('1a', replyTo: '1'), comment('2')];
    final changes = {
      '1': pending(PendingKind.edit, comment('1').copyWith(text: 'New text')),
      '1a': pending(PendingKind.delete, all[1]),
      'new 1': pending(PendingKind.add, comment('new 1', replyTo: '1')),
      'new 2': pending(PendingKind.add, comment('new 2')),
    };
    expect(threads(all, changes), [
      ['New text', 'Text new 1'],
      ['Text 2'],
      ['Text new 2'],
    ]);
    expect(countComments(buildThreads(all, changes)), 4);
  });

  test('knows when somebody last wrote', () {
    Comment at(int day, {String? replyTo, bool isDeleted = false}) => Comment(
      id: '$day',
      author: const Person(id: 'a', name: 'A'),
      createdOn: DateTime(2026, 1, day),
      text: '',
      replyTo: replyTo,
      isDeleted: isDeleted,
    );
    final [thread, other] = buildThreads([
      at(1),
      at(2),
      at(5, replyTo: '1'),
      at(7, replyTo: '1', isDeleted: true),
    ], const {});
    expect(thread.lastWrittenOn, DateTime(2026, 1, 5));
    expect(other.lastWrittenOn, DateTime(2026, 1, 2));
  });

  test('is resolved as the user has just chosen', () {
    List<bool> states(Map<String, bool> resolving) => [
      for (final thread in buildThreads(
        [comment('1'), comment('2').copyWith(isResolved: true)],
        // From before it was resolved.
        {'2': PendingComment(PendingKind.edit, comment('2'))},
        resolving,
      ))
        thread.isResolved,
    ];
    expect(states({}), [false, true]);
    expect(states({'1': true, '2': false}), [true, false]);
  });
}
