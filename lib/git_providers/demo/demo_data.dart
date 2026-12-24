import '../../core/models.dart';

const demoWorkspace = 'acme-pay';

class DemoPullRequest {
  const DemoPullRequest({
    required this.pullRequest,
    this.files = const [],
    this.builds = const [BuildResult('Build #1907', BuildState.passed)],
    this.hasConflicts = false,
  });

  final PullRequest pullRequest;
  final List<ChangedFile> files;
  final List<BuildResult> builds;
  final bool hasConflicts;
}

const _me = Person(id: 'me', name: 'Milda E.', isMe: true);
const _rasa = Person(id: 'rasa', name: 'Rasa K.');
const _jonas = Person(id: 'jonas', name: 'Jonas L.');
const _tomas = Person(id: 'tomas', name: 'Tomas S.');
const _asta = Person(id: 'asta', name: 'Asta M.');
const _nojus = Person(id: 'nojus', name: 'Nojus V.');
const _longName = Person(
  id: 'long',
  name: 'Maximiliana Konstantinopolska-Featherstonehaugh von Hohenberg',
);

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
    int? approvalsNeeded = 2,
    int comments = 0,
  }) => PullRequest(
    id: (repository: '$demoWorkspace/$repository', number: number),
    title: title,
    description: description,
    author: by,
    createdOn: now.subtract(age),
    sourceBranch: branch,
    destinationBranch: 'main',
    commit: 'c0ffee$number',
    reviewers: reviewers,
    approvalsNeeded: approvalsNeeded,
    commentCount: comments,
  );

  return [
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-api',
        482,
        'Retry failed webhooks with exponential backoff',
        by: _rasa,
        age: const Duration(minutes: 25),
        branch: 'feature/webhook-retry',
        reviewers: const [Reviewer(_jonas, _approved), Reviewer(_me)],
        comments: 5,
        description: '''
Webhook deliveries that fail with a 5xx or a timeout are now retried up to 5 times. The wait doubles after each attempt.

- 4xx responses are not retried
- Attempts are stored for the audit log''',
      ),
      files: [
        _file('docs/webhooks.md', 5, 0),
        _file('src/config/webhooks.ts', 6, 2),
        _file('src/webhooks/backoff.ts', 22, 0, FileChange.added, 1),
        _file('src/webhooks/deliver.ts', 15, 3, FileChange.modified, 3),
        _file('src/webhooks/legacyRetry.ts', 0, 3, FileChange.deleted),
        _file('src/webhooks/types.ts', 4, 1),
        _file('test/webhooks/deliver.test.ts', 34, 14, FileChange.modified, 1),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-web',
        479,
        'Show VAT breakdown on invoices',
        by: _jonas,
        age: const Duration(hours: 2),
        branch: 'feature/vat-breakdown',
        reviewers: const [Reviewer(_me), Reviewer(_asta)],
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
        _file('src/invoice/InvoicePage.tsx', 88, 41, FileChange.modified, 2),
        _file('src/invoice/VatBreakdown.tsx', 74, 0, FileChange.added),
        _file('src/invoice/vat.ts', 31, 20),
        _file('src/pdf/InvoicePdf.tsx', 21, 0),
      ],
      builds: const [
        BuildResult('Build #841', BuildState.passed),
        BuildResult('Visual tests', BuildState.running),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'ledger-core',
        131,
        'Upgrade Postgres driver to 8.x',
        by: _tomas,
        age: const Duration(hours: 5),
        branch: 'chore/postgres-8',
        reviewers: const [Reviewer(_me), Reviewer(_rasa)],
      ),
      files: [
        _file('package.json', 1, 1),
        _file('package-lock.json', 30, 34),
        _file('src/db/pool.ts', 7, 5),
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
        by: _asta,
        age: const Duration(hours: 26),
        branch: 'feature/iban-check',
        reviewers: const [Reviewer(_me, _approved), Reviewer(_tomas)],
        comments: 3,
        description: 'Uses the *mod 97* check. No request to the bank.',
      ),
      files: [
        _file('src/payouts/iban.ts', 40, 0, FileChange.added, 3),
        _file('src/payouts/save.ts', 12, 8),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'ledger-core',
        129,
        'Lock ledger rows during month-end close',
        by: _nojus,
        age: const Duration(hours: 30),
        branch: 'fix/month-end-lock',
        reviewers: const [Reviewer(_me, _changes), Reviewer(_tomas)],
        comments: 6,
        description: 'Prevents entries from being added while a month closes.',
      ),
      files: [
        _file('src/close/lock.ts', 61, 4, FileChange.modified, 6),
        _file('src/close/month.ts', 12, 15),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'reports',
        92,
        'Add a filter for refunded payments',
        by: _jonas,
        age: const Duration(hours: 50),
        branch: 'feature/refund-filter',
        reviewers: const [Reviewer(_me, _approved)],
        comments: 1,
      ),
      files: [_file('src/filters.ts', 58, 4, FileChange.modified, 1)],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-api',
        471,
        'Cache exchange rates for one hour',
        by: _me,
        age: const Duration(hours: 27),
        branch: 'feature/cache-rates',
        reviewers: const [
          Reviewer(_rasa, _approved),
          Reviewer(_jonas, _approved),
        ],
        comments: 4,
        description: 'Cuts requests to the rates service by about 95%.',
      ),
      files: [
        _file('src/rates/cache.ts', 41, 0, FileChange.added, 4),
        _file('src/rates/client.ts', 6, 12),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'reports',
        88,
        'Remove the legacy CSV export',
        by: _me,
        age: const Duration(hours: 74),
        branch: 'chore/remove-csv',
        reviewers: const [Reviewer(_asta, _approved), Reviewer(_nojus)],
        comments: 1,
      ),
      files: [
        _file('src/export/csv.ts', 0, 342, FileChange.deleted),
        _file('src/export/index.ts', 4, 48, FileChange.modified, 1),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'billing-web',
        465,
        'Split settings page into sections',
        by: _nojus,
        age: const Duration(hours: 98),
        branch: 'feature/settings-sections',
        reviewers: const [Reviewer(_rasa, _changes), Reviewer(_asta)],
        comments: 11,
      ),
      files: [
        _file('src/settings/Page.tsx', 40, 255, FileChange.modified, 11),
        _file('src/settings/Profile.tsx', 131, 0, FileChange.added),
        _file('src/settings/Security.tsx', 130, 0, FileChange.added),
      ],
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'design-system',
        1204,
        'Rename every icon to match the names that designers use in the '
            'shared library, replace old images with vector versions, and '
            'remove the ones that no screen has used since the 2024 redesign',
        by: _longName,
        age: const Duration(days: 12),
        branch: 'feature/rename-all-icons-to-match-the-shared-design-library',
        reviewers: const [Reviewer(_longName, _approved), Reviewer(_me)],
        approvalsNeeded: null,
        comments: 100,
      ),
      files: [
        _file('assets/icons/arrow.svg', 3, 3),
        _binary('assets/images/logo.png', FileChange.modified),
        _binary('assets/images/old-banner.png', FileChange.deleted),
        _renamed('assets/icons/bin.svg', 'assets/icons/trash.svg', 0, 0),
        _renamed('src/icons/old/Icon.tsx', 'src/icons/Icon.tsx', 12, 4),
        _file(
          'src/a/very/deeply/nested/folder/that/keeps/going/for/a/while/'
          'a-file-name-that-is-far-too-long-for-the-screen-of-a-phone.ts',
          10400,
          9800,
          FileChange.modified,
          100,
        ),
        _file('src/i18n/配信.json', 5, 0),
        _file('LICENSE', 1, 1),
        for (var i = 1; i <= 300; i++)
          _file('src/icons/generated/Icon$i.tsx', i % 7 + 1, i % 3),
      ],
      builds: const [],
      hasConflicts: true,
    ),
    DemoPullRequest(
      pullRequest: pullRequest(
        'reports',
        95,
        'Start a nightly job',
        by: _me,
        age: const Duration(days: 45),
        branch: 'feature/nightly',
        approvalsNeeded: 0,
      ),
      builds: const [],
    ),
  ];
}

ChangedFile _file(
  String path,
  int added,
  int removed, [
  FileChange change = FileChange.modified,
  int comments = 0,
]) => ChangedFile(
  path: path,
  change: change,
  fingerprint: '$path+$added-$removed',
  lines: (added: added, removed: removed),
  commentCount: comments,
);

ChangedFile _renamed(String from, String to, int added, int removed) =>
    ChangedFile(
      path: to,
      oldPath: from,
      change: FileChange.renamed,
      fingerprint: '$from>$to+$added-$removed',
      lines: (added: added, removed: removed),
    );

ChangedFile _binary(String path, FileChange change) => ChangedFile(
  path: path,
  change: change,
  fingerprint: '$path binary',
  isBinary: true,
);
