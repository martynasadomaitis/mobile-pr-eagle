import '../../core/models.dart';
import 'demo_files.dart';
import 'demo_people.dart';

/// The comments of `billing-api #482`, as in the design.
List<Comment> webhookComments(DateTime now) {
  Comment comment(
    String id,
    Person author,
    int minutesAgo,
    String text, {
    String? replyTo,
    CommentPlace? place,
  }) => Comment(
    id: id,
    author: author,
    createdOn: now.subtract(Duration(minutes: minutesAgo)),
    text: text,
    replyTo: replyTo,
    place: place,
  );
  CommentPlace line(String path, int number) =>
      (path: path, lines: (side: FileSide.now, first: number, last: number));

  final sleep = line('src/webhooks/deliver.ts', 20);
  return [
    comment(
      'sleep',
      jonas,
      18,
      'This also waits 16 s after the last attempt. Can we skip the final '
          'sleep?',
      place: sleep,
    ),
    comment(
      'jitter',
      jonas,
      17,
      'Please add some jitter so that hooks do not all retry at once.',
      place: line('src/webhooks/backoff.ts', 16),
    ),
    comment(
      'sleep-2',
      rasa,
      12,
      'Good catch. I will check the attempt number first.',
      replyTo: 'sleep',
      place: sleep,
    ),
    comment(
      'timeout',
      me,
      9,
      'Can we add a case for a timeout too?',
      place: line('test/webhooks/deliver.test.ts', 26),
    ),
    comment(
      'sleep-3',
      me,
      6,
      'Agreed, the last wait only delays the error.',
      replyTo: 'sleep',
      place: sleep,
    ),
  ];
}

/// Comments with Markdown that is wider than a phone.
List<Comment> wideComments(DateTime now) => [
  Comment(
    id: 'wide',
    author: asta,
    createdOn: now.subtract(const Duration(minutes: 80)),
    text: '''
I compared the totals of last month:

| Country | Rate | Before | After | Difference | Invoices checked |
|---|---|---|---|---|---|
| Lithuania | 21% | 10,204.00 | 10,204.01 | 0.01 | 1,204 |
| Germany | 19% | 8,777.15 | 8,777.15 | 0.00 | 981 |''',
  ),
  Comment(
    id: 'wide-2',
    author: me,
    createdOn: now.subtract(const Duration(minutes: 70)),
    text: '''
Could this be **one** component? For example:

```tsx
<VatBreakdown lines={invoice.lines} currency={invoice.currency} showsEmptyRates={false} />
```''',
    place: (
      path: 'src/invoice/InvoicePage.tsx',
      lines: (side: FileSide.now, first: 13, last: 15),
    ),
  ),
];

/// As many comments on every file as it says it has. One of them is outdated,
/// one is about the whole file, one is deleted but has an answer, and some are
/// resolved.
List<Comment> generatedComments(List<DemoFile> files, DateTime now) {
  final comments = <Comment>[];
  for (final demo in files) {
    final count = demo.commentCount;
    if (count == 0) continue;
    final path = demo.file.path;
    final changes = demo.changes;
    Comment? first;
    for (var i = 0; i < count; i++) {
      // The first of very many has a long discussion.
      final isReply = first != null && (count > 50 && i < 40 || i % 3 == 2);
      final change = changes[(i ~/ 3 * 7) % changes.length];
      final comment = Comment(
        id: '$path $i',
        author: const [rasa, jonas, me, tomas, longName][i % 5],
        createdOn: now.subtract(Duration(minutes: 47 * (count - i) + 5)),
        text: _texts[i % _texts.length],
        replyTo: isReply ? first.id : null,
        place: isReply
            ? first.place
            : (path: path, lines: i == 3 ? null : change),
        isOutdated: !isReply && i == 4,
        isResolved: !isReply && i > 0 && i % 7 == 0,
      );
      comments.add(comment);
      if (!isReply) first = comment;
    }
    if (count == 6) comments[1] = comments[1].copyWith(isDeleted: true);
  }
  return comments;
}

const _texts = [
  'Is this name clear enough? I had to read it twice.',
  'This could move to its own function.',
  'Good point, thanks.',
  'What happens when the list is empty? Please add a test for that case, and '
      'one where two requests arrive at the same time.',
  'Nice!',
  '`attempt` starts at 1 here, but at 0 in `check4`.',
  'Fixed in the next commit.',
];
