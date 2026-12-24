# PR Eagle

A Flutter app for reviewing pull requests on a phone. Start with [the implementation plan](docs/implementation-plan.md).

## Making a change

1. Update the feature's document in `docs/features/<feature>/<feature>.md` in the same change. **Requirements** states what was requested. **Implementation** describes how it works.
2. Run the checks: `dart format lib test integration_test test_driver`, `flutter analyze` and `flutter test`.
3. Review the change as described below, before committing it.

## Code review

Every change gets up to three rounds of code review. A round reviews the whole change, fixes the real problems it finds, and runs the checks again.

- **Rounds 1 and 2** look for anything worth fixing: bugs, missed requirements, missing tests, needless complexity and documents that no longer match the code.
- **Round 3** looks only for important problems: crashes, wrong behaviour, lost data, security problems and requirements that are not met. Leave smaller things alone.
- Stop early when a round finds nothing to fix. There is no fourth round.
- When reporting the change, say how many rounds ran, what they fixed, and any known problem left unfixed.
