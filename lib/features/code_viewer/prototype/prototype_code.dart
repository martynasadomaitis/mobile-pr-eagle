import '../../../core/highlight/highlighter.dart';
import '../code_colors.dart';
import '../code_document.dart';

/// Added lines, as first and last line number.
const _added = [(12, 21), (62, 64), (601, 640), (3200, 3201), (4990, 4992)];

/// Removed lines, keyed by the number of the line they come before.
const _removed = {
  12: [
    '\tconst res = await post(hook.url, event);',
    '\tif (res.ok) return res;',
  ],
  601: ['  // The old check', '  return false;'],
  1500: ['export function legacyRetry() {', '  return retry(3);', '}', ''],
  3200: ['  const label = hook.id;'],
};

/// A made-up TypeScript file of [length] lines, starting with a change.
String prototypeSource(int length) {
  const start = r'''
import { post, sleep } from '../http';
import { backoff } from './backoff';
import { saveAttempt } from './audit';
import { DeliveryError, Hook, Event } from './types';

const MAX_ATTEMPTS = 5;

export async function deliver(
	hook: Hook,
	event: Event,
) {
	for (let i = 1; i <= MAX_ATTEMPTS; i++) {
		const res = await post(hook.url, event);
		await saveAttempt(hook.id, i, res);

		if (res.ok) return res;
		if (res.status < 500) break;

		// 1 s, 2 s, 4 s, 8 s, 16 s
		await sleep(backoff(i));
	}

	throw new DeliveryError(hook.id);
}

/* Greetings used by the test page.
   They check text that is not Latin. */
export const greetings = ['Ačiū už pagalbą', 'Дякую', '配信に失敗しました', '👩‍💻 done'];
''';
  final lines = start.split('\n');
  for (var n = 1; lines.length < length; n++) {
    lines.addAll([
      'export function check$n(hook: Hook, attempt = $n): boolean {',
      "  const label = `hook \${hook.id} attempt \${attempt}`; // used in the log",
      "  if (!hook.enabled || hook.deletedAt) return log.warn(label, { reason: 'inactive', attempt, limit: MAX_ATTEMPTS, url: hook.url });",
      '  return attempt * $n < 1_000 && label.length > 0;',
      '}',
      '',
    ]);
  }
  return lines.take(length).join('\n');
}

/// The prototype file as a unified diff with changes spread through it.
///
/// Gives plain text at once, and the same lines with colours when ready.
Stream<List<CodeLine>> loadPrototypeLines(int length) async* {
  final source = prototypeSource(length);
  yield _diff(source, null);
  yield _diff(source, await highlightInBackground(source, 'typescript'));
}

List<CodeLine> _diff(String source, List<List<HighlightToken>>? tokens) {
  final text = source.split('\n');
  final lines = <CodeLine>[];
  var oldNumber = 1;
  for (var number = 1; number <= text.length; number++) {
    for (final removed in _removed[number] ?? const <String>[]) {
      lines.add(
        CodeLine(removed, number: oldNumber++, kind: CodeLineKind.removed),
      );
    }
    final added = _added.any((r) => number >= r.$1 && number <= r.$2);
    if (!added) oldNumber++;
    lines.add(
      CodeLine(
        text[number - 1],
        number: number,
        kind: added ? CodeLineKind.added : CodeLineKind.context,
        spans: [
          for (final token in tokens?[number - 1] ?? const <HighlightToken>[])
            CodeSpan(token.start, token.end, CodeColors.forScope(token.scope)),
        ],
      ),
    );
  }
  return lines;
}
