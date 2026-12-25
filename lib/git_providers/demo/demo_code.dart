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
 
 ## Delivery
 
 Answer with a **2xx** status within 10 seconds.
+
+A delivery that fails is tried again up to 5 times. The wait doubles after
+each attempt: 1 s, 2 s, 4 s, 8 s and 16 s.
+
+> Answers with a 4xx status are *not* tried again.
 
 ## Signature
 
 Every request has an `X-Signature` header.'''),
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
  writtenFile(
    'src/webhooks/backoff.ts',
    r'''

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
+}''',
    change: FileChange.added,
    comments: 1,
  ),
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
 }''', comments: 3),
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
  generatedFile('test/webhooks/deliver.test.ts', 34, 14, comments: 1),
];
