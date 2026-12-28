/// What the app asks GitHub's GraphQL API. The names are those of the
/// operations.
library;

const _person = '''
  __typename
  login
  ... on User { databaseId name }
  ... on Bot { databaseId }
  ... on Mannequin { databaseId }
  ... on Organization { databaseId }
''';

/// The name of a team needs a permission that the app does not ask for.
/// Without it, GitHub gives no reviewer at all.
const _requestedReviewer = '''
  requestedReviewer {
    __typename
    ... on User { databaseId login name }
    ... on Bot { databaseId login }
    ... on Mannequin { databaseId login }
    ... on Team { combinedSlug }
  }
''';

const _pullRequest =
    '''
  id
  number
  title
  state
  isDraft
  createdAt
  headRefName
  headRefOid
  baseRefName
  isCrossRepository
  headRepositoryOwner { login }
  totalCommentsCount
  author { $_person }
  repository {
    mergeCommitAllowed
    squashMergeAllowed
    rebaseMergeAllowed
    viewerDefaultMergeMethod
    deleteBranchOnMerge
  }
  reviewRequests(first: 50) { nodes { $_requestedReviewer } }
  latestOpinionatedReviews(first: 50) {
    nodes { state author { $_person } }
  }
  latestReviews(first: 50) { nodes { author { $_person } } }
  timelineItems(last: 50, itemTypes: [REVIEW_REQUESTED_EVENT]) {
    nodes { ... on ReviewRequestedEvent { $_requestedReviewer } }
  }
''';

const openPullRequests =
    '''
query OpenPullRequests(\$owner: String!, \$name: String!, \$after: String) {
  repository(owner: \$owner, name: \$name) {
    pullRequests(
      first: 50
      after: \$after
      states: [OPEN]
      orderBy: {field: CREATED_AT, direction: DESC}
    ) {
      pageInfo { hasNextPage endCursor }
      nodes { $_pullRequest }
    }
  }
}
''';

/// Only the search knows which teams the user is in.
const askedForReview = r'''
query AskedForReview($search: String!, $after: String) {
  search(type: ISSUE, query: $search, first: 100, after: $after) {
    pageInfo { hasNextPage endCursor }
    nodes { ... on PullRequest { id } }
  }
}
''';

const _onPullRequest = r'$owner: String!, $name: String!, $number: Int!';
const _open = r'''
  repository(owner: $owner, name: $name) {
    pullRequest(number: $number) {
''';

const pullRequest =
    '''
query PullRequest($_onPullRequest) { $_open $_pullRequest body } } }
''';

const lineCounts =
    '''
query LineCounts($_onPullRequest) { $_open additions deletions } } }
''';

const builds =
    '''
query Builds($_onPullRequest, \$after: String) {
  $_open
    statusCheckRollup {
      contexts(first: 100, after: \$after) {
        pageInfo { hasNextPage endCursor }
        nodes {
          __typename
          ... on CheckRun { name status conclusion }
          ... on StatusContext { context state }
        }
      }
    }
  } }
}
''';

/// The rules come from the older branch protection and from rulesets.
const mergeChecks =
    '''
query MergeChecks($_onPullRequest) {
  $_open
    mergeable
    mergeStateStatus
    reviewDecision
    latestOpinionatedReviews(first: 100) { nodes { state } }
    baseRef {
      refUpdateRule { requiredApprovingReviewCount }
      rules(first: 100) {
        nodes {
          parameters {
            ... on PullRequestParameters { requiredApprovingReviewCount }
          }
        }
      }
    }
  } }
}
''';

/// Only the user sees their own review that is not submitted yet.
const beforeComment =
    '''
query BeforeComment($_onPullRequest) {
  $_open headRefOid reviews(first: 1, states: [PENDING]) { totalCount } } }
}
''';

/// What is needed before changing something.
const current =
    '''
query Current($_onPullRequest) {
  $_open
    id
    isDraft
    headRefOid
    isMergeQueueEnabled
    isCrossRepository
    headRef { id }
    repository { deleteBranchOnMerge }
    latestOpinionatedReviews(first: 100) {
      nodes { fullDatabaseId state author { $_person } }
    }
  } }
}
''';

const comments =
    '''
query Comments($_onPullRequest, \$after: String) {
  $_open
    comments(first: 100, after: \$after) {
      pageInfo { hasNextPage endCursor }
      nodes { fullDatabaseId createdAt body author { $_person } }
    }
  } }
}
''';

/// The texts that people wrote when approving or requesting changes.
const reviews =
    '''
query Reviews($_onPullRequest, \$after: String) {
  $_open
    reviews(first: 100, after: \$after) {
      pageInfo { hasNextPage endCursor }
      nodes { fullDatabaseId state submittedAt body author { $_person } }
    }
  } }
}
''';

const _threadComments =
    '''
  pageInfo { hasNextPage endCursor }
  nodes { fullDatabaseId state publishedAt body author { $_person } }
''';

const threads =
    '''
query Threads($_onPullRequest, \$after: String) {
  $_open
    reviewThreads(first: 50, after: \$after) {
      pageInfo { hasNextPage endCursor }
      nodes {
        id
        isResolved
        isOutdated
        path
        subjectType
        diffSide
        startDiffSide
        line
        startLine
        originalLine
        originalStartLine
        comments(first: 100) { $_threadComments }
      }
    }
  } }
}
''';

/// The rest of a long thread.
const threadComments =
    '''
query ThreadComments(\$thread: ID!, \$after: String) {
  node(id: \$thread) {
    ... on PullRequestReviewThread {
      comments(first: 100, after: \$after) { $_threadComments }
    }
  }
}
''';

const fileSize = r'''
query FileSize($owner: String!, $name: String!, $file: String!) {
  repository(owner: $owner, name: $name) {
    object(expression: $file) { ... on Blob { byteSize } }
  }
}
''';

const reply = r'''
mutation Reply($thread: ID!, $body: String!) {
  addPullRequestReviewThreadReply(
    input: {pullRequestReviewThreadId: $thread, body: $body}
  ) {
    comment { fullDatabaseId createdAt }
  }
}
''';

const resolve = r'''
mutation Resolve($thread: ID!) {
  resolveReviewThread(input: {threadId: $thread}) { clientMutationId }
}
''';

const unresolve = r'''
mutation Unresolve($thread: ID!) {
  unresolveReviewThread(input: {threadId: $thread}) { clientMutationId }
}
''';

const toDraft = r'''
mutation ToDraft($id: ID!) {
  convertPullRequestToDraft(input: {pullRequestId: $id}) { clientMutationId }
}
''';

const toReady = r'''
mutation ToReady($id: ID!) {
  markPullRequestReadyForReview(input: {pullRequestId: $id}) {
    clientMutationId
  }
}
''';

const enqueue = r'''
mutation Enqueue($id: ID!, $commit: GitObjectID!) {
  enqueuePullRequest(input: {pullRequestId: $id, expectedHeadOid: $commit}) {
    clientMutationId
  }
}
''';

const deleteBranch = r'''
mutation DeleteBranch($branch: ID!) {
  deleteRef(input: {refId: $branch}) { clientMutationId }
}
''';
