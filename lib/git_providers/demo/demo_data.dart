import 'dart:typed_data';

import '../../core/models.dart';
import 'demo_code.dart';
import 'demo_comments.dart';
import 'demo_files.dart';
import 'demo_images.dart';
import 'demo_people.dart';

const demoWorkspace = 'acme-pay';

class DemoPullRequest {
  const DemoPullRequest({
    required this.pullRequest,
    this.files = const [],
    this.builds = const [BuildResult('Build #1907', BuildState.passed)],
    this.approvalsNeeded = 2,
    this.conflicts = const {},
    this.comments = generatedComments,
  });

  final PullRequest pullRequest;
  final List<DemoFile> files;
  final List<BuildResult> builds;
  final int? approvalsNeeded;

  /// The files that conflict with the destination branch, by their old path. It
  /// has replaced a word in each, or deleted those without one.
  final Map<String, ({String word, String now})?> conflicts;
  bool get hasConflicts => conflicts.isNotEmpty;

  /// Finds places for comments, which takes a while in a long file.
  final List<Comment> Function(List<DemoFile> files, DateTime now) comments;
}

const _approved = ReviewState.approved;
const _changes = ReviewState.changesRequested;

/// Pull requests from the design, then ones that are difficult to show.
List<DemoPullRequest> buildDemoData(DateTime now) {
  PullRequest pullRequest(
    String repository,
    int number,
    String title, {
    required Person by,
    required Duration age,
    required String branch,
    List<Reviewer> reviewers = const [],
    String description = '',
    int comments = 0,
    bool isDraft = false,
    List<MergeStrategy> strategies = const [
      MergeStrategy.squash,
      MergeStrategy.mergeCommit,
      MergeStrategy.fastForward,
    ],
  }) => PullRequest(
    id: (repository: '$demoWorkspace/$repository', number: number),
    title: title,
    description: description,
    author: by,
    createdOn: now.subtract(age),
    sourceBranch: branch,
    destinationBranch: 'main',
    commit: 'c0ffee$number',
    isDraft: isDraft,
    reviewers: reviewers,
    commentCount: comments,
    mergeStrategies: strategies,
    deletesSourceBranch: true,
  );

  return [
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-api',
        482,
        'Retry failed webhooks with exponential backoff',
        by: rasa,
        age: const Duration(minutes: 25),
        branch: 'feature/webhook-retry',
        reviewers: const [Reviewer(jonas, _approved), Reviewer(me)],
        comments: 5,
        description: '''
Webhook deliveries that fail with a 5xx or a timeout are now retried up to 5 times. The wait doubles after each attempt.

- 4xx responses are not retried
- Attempts are stored for the audit log''',
      ),
      files: webhookFiles,
      comments: (_, now) => webhookComments(now),
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-web',
        479,
        'Show VAT breakdown on invoices',
        by: jonas,
        age: const Duration(hours: 2),
        branch: 'feature/vat-breakdown',
        reviewers: const [Reviewer(me), Reviewer(asta)],
        comments: 2,
        description: '''
## Why

Customers in the EU need the VAT amount **per rate**, not only the total. See the [VAT guide](https://example.com/vat).

## What changed

1. The invoice page groups lines by VAT rate
2. The PDF uses the same component

| Rate | Example |
|---|---|
| 21% | Software |
| 9% | Books |

```ts
const byRate = groupBy(lines, (line) => line.vatRate);
```

> Rounding still happens once, on the total.

![Invoice with two VAT rates](https://example.com/invoice.png)''',
      ),
      files: [
        generatedFile('src/invoice/InvoicePage.tsx', 88, 41),
        generatedFile(
          'src/invoice/VatBreakdown.tsx',
          74,
          0,
          change: FileChange.added,
        ),
        generatedFile('src/invoice/vat.ts', 31, 20),
        generatedFile('src/pdf/InvoicePdf.tsx', 21, 0),
      ],
      builds: const [
        BuildResult('Build #841', BuildState.passed),
        BuildResult('Visual tests', BuildState.running),
      ],
      comments: (_, now) => wideComments(now),
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'ledger-core',
        131,
        'Upgrade Postgres driver to 8.x',
        by: tomas,
        age: const Duration(hours: 5),
        branch: 'chore/postgres-8',
        reviewers: const [Reviewer(me), Reviewer(rasa)],
      ),
      files: [
        generatedFile('package.json', 1, 1),
        generatedFile('package-lock.json', 30, 34, length: 1200),
        // Windows line breaks.
        generatedFile('src/db/pool.ts', 7, 5, lineBreak: '\r'),
      ],
      builds: const [
        BuildResult('Build #655', BuildState.failed),
        BuildResult('Lint', BuildState.passed),
        BuildResult('Deploy preview', BuildState.stopped),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-api',
        476,
        'Validate IBAN before saving payout details',
        by: asta,
        age: const Duration(hours: 26),
        branch: 'feature/iban-check',
        reviewers: const [Reviewer(me, _approved), Reviewer(tomas)],
        comments: 3,
        description: 'Uses the *mod 97* check. No request to the bank.',
      ),
      files: [
        generatedFile(
          'src/payouts/iban.ts',
          40,
          0,
          change: FileChange.added,
          comments: 3,
        ),
        generatedFile('src/payouts/save.ts', 12, 8),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'ledger-core',
        129,
        'Lock ledger rows during month-end close',
        by: nojus,
        age: const Duration(hours: 30),
        branch: 'fix/month-end-lock',
        reviewers: const [Reviewer(me, _changes), Reviewer(tomas)],
        // One more was deleted.
        comments: 5,
        description: 'Prevents entries from being added while a month closes.',
      ),
      files: [
        generatedFile('src/close/lock.ts', 61, 4, comments: 6, length: 5000),
        generatedFile('src/close/month.ts', 12, 15),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'reports',
        92,
        'Add a filter for refunded payments',
        by: jonas,
        age: const Duration(hours: 50),
        branch: 'feature/refund-filter',
        reviewers: const [Reviewer(me, _approved)],
        comments: 1,
      ),
      files: [generatedFile('src/filters.ts', 58, 4, comments: 1)],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-api',
        471,
        'Cache exchange rates for one hour',
        by: me,
        age: const Duration(hours: 27),
        branch: 'feature/cache-rates',
        reviewers: const [
          Reviewer(rasa, _approved),
          Reviewer(jonas, _approved),
        ],
        comments: 4,
        description: 'Cuts requests to the rates service by about 95%.',
      ),
      files: [
        generatedFile(
          'src/rates/cache.ts',
          41,
          0,
          change: FileChange.added,
          comments: 4,
        ),
        generatedFile('src/rates/client.ts', 6, 12),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'reports',
        88,
        'Remove the legacy CSV export',
        by: me,
        age: const Duration(hours: 74),
        branch: 'chore/remove-csv',
        reviewers: const [Reviewer(asta, _approved), Reviewer(nojus)],
        comments: 1,
      ),
      files: [
        generatedFile('src/export/csv.ts', 0, 342, change: FileChange.deleted),
        generatedFile('src/export/index.ts', 4, 48, comments: 1),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-web',
        465,
        'Split settings page into sections',
        by: nojus,
        age: const Duration(hours: 98),
        branch: 'feature/settings-sections',
        reviewers: const [Reviewer(rasa, _changes), Reviewer(asta)],
        comments: 11,
        isDraft: true,
      ),
      files: [
        generatedFile('src/settings/Page.tsx', 40, 255, comments: 11),
        generatedFile(
          'src/settings/Profile.tsx',
          131,
          0,
          change: FileChange.added,
        ),
        generatedFile(
          'src/settings/Security.tsx',
          130,
          0,
          change: FileChange.added,
        ),
      ],
    ),
    DemoPullRequest(
      approvalsNeeded: null,
      pullRequest: pullRequest(
        'design-system',
        1204,
        'Rename every icon to match the names that designers use in the '
            'shared library, replace old images with vector versions, and '
            'remove the ones that no screen has used since the 2024 redesign',
        by: longName,
        age: const Duration(days: 12),
        branch: 'feature/rename-all-icons-to-match-the-shared-design-library',
        reviewers: const [Reviewer(longName, _approved), Reviewer(me)],
        comments: 100,
      ),
      files: [
        arrowFile,
        minifiedFile,
        binaryFile(
          'assets/fonts/icons.woff2',
          old: Uint8List(49356),
          now: Uint8List(52633),
        ),
        binaryFile('assets/images/logo.png', old: oldLogo, now: newLogo),
        binaryFile('assets/images/old-banner.png', old: oldBanner),
        trashFile,
        generatedFile(
          'src/icons/Icon.tsx',
          12,
          4,
          change: FileChange.renamed,
          oldPath: 'src/icons/old/Icon.tsx',
        ),
        generatedFile(
          'src/a/very/deeply/nested/folder/that/keeps/going/for/a/while/'
          'a-file-name-that-is-far-too-long-for-the-screen-of-a-phone.ts',
          10400,
          9800,
          comments: 100,
        ),
        translationFile,
        licenseFile,
        for (var i = 1; i <= 300; i++)
          generatedFile('src/icons/generated/Icon$i.tsx', i % 7 + 1, i % 3),
      ],
      builds: const [],
      conflicts: const {
        'assets/icons/names.min.json': (word: 'bin', now: 'rubbish'),
        'src/icons/old/Icon.tsx': (word: 'retry', now: 'tries'),
        'src/icons/generated/Icon12.tsx': null,
      },
    ),
    DemoPullRequest(
      approvalsNeeded: 0,
      pullRequest: pullRequest(
        'reports',
        95,
        'Start a nightly job',
        by: me,
        age: const Duration(days: 45),
        branch: 'feature/nightly',
        isDraft: true,
        strategies: MergeStrategy.values,
      ),
      builds: const [],
    ),
  ];
}
