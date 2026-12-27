import '../../core/models.dart';
import 'demo_files.dart';

/// Has no line break at its end.
final licenseFile = writtenFile('LICENSE', r'''

 MIT License
 
-Copyright (c) 2025 Acme Pay
+Copyright (c) 2026 Acme Pay''', endsWithBreak: false);

/// Has text that is not Latin, in lines of very different lengths.
final translationFile = writtenFile('src/i18n/配信.json', r'''

 {
   "delivery.title": "配信",
+  "delivery.failed": "配信に失敗しました。しばらくしてからもう一度お試しください。問題が続く場合は、サポートまでご連絡ください。",
+  "delivery.thanks": "Ačiū už pagalbą",
+  "delivery.team": "👩‍💻 Команда доставки",
+  "delivery.greeting": "مرحبا بالعالم",
+  "delivery.long": "This sentence is long on purpose, so that the viewer has to scroll sideways or wrap it, depending on how the phone is held and on which view is open.",
   "delivery.end": "終"
 }''');

/// The files of `billing-api #482`, as in the design.
final webhookFiles = [
  writtenFile('docs/webhooks.md', r'''

 # Webhooks
 
 We send a `POST` request to your URL when something happens.
 
 ![A request that your server accepts](images/delivery.svg)
 
 ## Delivery
 
-Answer with a **2xx** status within 30 seconds.
+Answer with a **2xx** status within 10 seconds.
+
+A delivery that fails is tried again up to 5 times. The wait doubles after
+each attempt: 1 s, 2 s, 4 s, 8 s and 16 s.
+
+> Answers with a 4xx status are *not* tried again.
 
 ## Signature
 
 Every request has an `X-Signature` header. To check it:
 
 1. Take the body as it was sent.
+1. Put the time from the `X-Sent-At` header before it.
 1. Sign it with your secret key.
 1. Compare the result with the header.'''),
  writtenFile('src/config/webhooks.ts', r'''

 import { env } from './env';
 
 export const webhooks = {
-  timeout: 30_000,
-  retry: false,
+  timeout: env.number('WEBHOOK_TIMEOUT', 10_000),
+  retry: {
+    attempts: 5,
+    firstWait: 1_000,
+    factor: 2,
+  },
   userAgent: 'acme-pay-webhooks/1',
   signatureHeader: 'X-Signature',
 };'''),
  writtenFile('src/webhooks/backoff.ts', r'''

+const FIRST_WAIT = 1_000;
+const LONGEST_WAIT = 60_000;
+
+/**
+ * How long to wait after a failed attempt, in milliseconds.
+ *
+ * The wait doubles every time:
+ *   attempt 1 waits 1 s
+ *   attempt 2 waits 2 s
+ *   attempt 3 waits 4 s
+ */
+export function backoff(attempt: number): number {
+  if (attempt < 1) {
+    throw new RangeError(`Attempt ${attempt} does not exist`);
+  }
+  const wait = FIRST_WAIT * 2 ** (attempt - 1);
+  return Math.min(wait, LONGEST_WAIT);
+}
+
+export function totalWait(attempts: number): number {
+  return attempts < 1 ? 0 : backoff(attempts) + totalWait(attempts - 1);
+}''', change: FileChange.added),
  writtenFile('src/webhooks/deliver.ts', r'''

-import { post } from '../http';
+import { post, sleep } from '../http';
+import { backoff } from './backoff';
+import { saveAttempt } from './audit';
 import { DeliveryError, Hook, Event } from './types';
 
+const MAX_ATTEMPTS = 5;
+
 export async function deliver(
   hook: Hook,
   event: Event,
 ) {
-  const res = await post(hook.url, event);
-  if (res.ok) return res;
+  for (let i = 1; i <= MAX_ATTEMPTS; i++) {
+    const res = await post(hook.url, event);
+    await saveAttempt(hook.id, i, res);
+
+    if (res.ok) return res;
+    if (res.status < 500) break;
+
+    // 1 s, 2 s, 4 s, 8 s, 16 s
+    await sleep(backoff(i));
+  }
 
   throw new DeliveryError(hook.id);
 }
 
 // Used by the admin panel
 export async function ping(hook: Hook) {
   const res = await post(hook.url, { type: 'ping' });
   return res.ok;
 }
 
 export function isActive(hook: Hook) {
   return hook.enabled && !hook.deletedAt;
 }'''),
  writtenFile('src/webhooks/legacyRetry.ts', r'''

-export function legacyRetry() {
-  return retry(3);
-}''', change: FileChange.deleted),
  writtenFile('src/webhooks/types.ts', r'''

 export interface Hook {
   id: string;
   url: string;
   enabled: boolean;
   deletedAt?: Date;
 }
 
 export type Event = { type: string; data?: unknown };
 
 export class DeliveryError extends Error {
-  constructor(hookId: string) {
+  constructor(
+    readonly hookId: string,
+    readonly attempts = 1,
+  ) {
     super(`Could not deliver to ${hookId}`);
   }
 }'''),
  generatedFile('test/webhooks/deliver.test.ts', 34, 14),
];

final arrowFile = writtenFile('assets/icons/arrow.svg', '''

 <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48">
-  <circle cx="24" cy="24" r="22" fill="#5B7083"/>
-  <path d="M14 24h18" stroke="#FFFFFF" stroke-width="3"/>
-  <path d="M26 16l8 8-8 8" fill="none" stroke="#FFFFFF" stroke-width="3"/>
+  <rect x="2" y="2" width="44" height="44" rx="12" fill="#17324D"/>
+  <path d="M12 24h20" stroke="#FFC22E" stroke-width="5"/>
+  <path d="M24 13l11 11-11 11" fill="none" stroke="#FFC22E" stroke-width="5"/>
 </svg>''');

final trashFile = writtenFile(
  'assets/icons/trash.svg',
  '''

 <svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24">
   <path d="M4 7h16M10 3h4M6 7l1 14h10l1-14" fill="none" stroke="#1B1815"/>
 </svg>''',
  change: FileChange.renamed,
  oldPath: 'assets/icons/bin.svg',
);

/// All in one line, as tools write it.
final minifiedFile = DemoFile(
  const ChangedFile(
    path: 'assets/icons/names.min.json',
    change: FileChange.modified,
    fingerprint: 'names.min.json',
    lines: (added: 1, removed: 1),
  ),
  endsWithBreak: false,
  lines: () {
    String line(String middle) => [
      '{"icons":[',
      for (var i = 0; i < 1000; i++)
        i == 3 ? middle : '{"name":"icon-$i","size":${16 + i % 3 * 8}},',
      '{"name":"zoom","size":24}]}',
    ].join();
    return [
      '-${line('{"name":"bin","size":16},')}',
      '+${line('{"name":"trash","size":24},')}',
    ];
  },
);
