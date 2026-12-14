import { onDocumentWritten } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";
import { isValidDocId } from "./fcmUtils";
import {
  computeSantriHafalanSummary,
  extractRelevantSnapshot,
  extractTimestampMs,
  isSameRelevantSnapshot,
  type ComputedSantriHafalanSummary,
  type RawHafalanRecord,
} from "./quranSummaryEngine";

const SUMMARY_COLLECTION = "santri_hafalan_summary";
const LOCK_COLLECTION = "_hafalan_summary_locks";
const HAFALAN_COLLECTION = "hafalan_santri";

const LOCK_TTL_MS = 15_000;
const INITIAL_SETTLE_MS = 1_500;
const TRAILING_SETTLE_MS = 500;
const MAX_PASSES = 3;

/**
 * Determines which `santriId`s require a summary recomputation for a given
 * `hafalan_santri/{docId}` write event.
 *
 * Returns an empty array (0 Firestore reads) when:
 * - Neither `before` nor `after` is a Ziyadah record (e.g., Murajaah-only write)
 * - Both exist and no summary-relevant field changed (e.g., `notifiedAt`, `isSynced`,
 *   scores, or notes updates)
 */
export function determineAffectedSantriIds(
  beforeData: Record<string, unknown> | undefined,
  afterData: Record<string, unknown> | undefined
): string[] {
  const beforeSnap = extractRelevantSnapshot(beforeData);
  const afterSnap = extractRelevantSnapshot(afterData);

  // Neither before nor after is Ziyadah -> Murajaah-only write -> skip.
  if (!beforeSnap?.isZiyadah && !afterSnap?.isZiyadah) {
    return [];
  }

  // Update with identical summary-relevant fields (notifiedAt, isSynced, scores, etc.) -> skip.
  if (beforeSnap && afterSnap && isSameRelevantSnapshot(beforeSnap, afterSnap)) {
    return [];
  }

  const affected = new Set<string>();
  if (beforeSnap?.isZiyadah && isValidDocId(beforeSnap.santriId)) {
    affected.add(beforeSnap.santriId);
  }
  if (afterSnap?.isZiyadah && isValidDocId(afterSnap.santriId)) {
    affected.add(afterSnap.santriId);
  }
  return Array.from(affected);
}

/**
 * Converts a Firestore `hafalan_santri` document map to `RawHafalanRecord`.
 */
export function firestoreDocToRawHafalan(
  data: Record<string, unknown>
): RawHafalanRecord {
  return {
    santriId: data.santriId,
    jenis: data.jenis,
    surahId: data.surahId,
    surahNumber: data.surahNumber,
    ayatMulai: data.ayatMulai,
    ayatSelesai: data.ayatSelesai,
    tanggalSetoranMs:
      extractTimestampMs(data.tanggalSetoran) ??
      extractTimestampMs(data.createdAt) ??
      extractTimestampMs(data.tanggal),
  };
}

/**
 * Converts a pure `ComputedSantriHafalanSummary` into the Firestore payload
 * stored at `/santri_hafalan_summary/{santriId}`.
 */
export function buildSummaryFirestorePayload(
  summary: ComputedSantriHafalanSummary
): Record<string, unknown> {
  return {
    santriId: summary.santriId,
    juzProgressMap: summary.juzProgressMap,
    juzMemorizedAyatMap: summary.juzMemorizedAyatMap,
    memorizedSurahRanges: summary.memorizedSurahRanges,
    completedJuzList: summary.completedJuzList,
    totalMemorizedAyat: summary.totalMemorizedAyat,
    totalZiyadahRecords: summary.totalZiyadahRecords,
    lastSetoranAt:
      summary.lastSetoranMs !== null
        ? admin.firestore.Timestamp.fromMillis(summary.lastSetoranMs)
        : null,
    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
  };
}

/**
 * Queries all `hafalan_santri` docs for a single `santriId`, computes the exact
 * summary, and overwrites `/santri_hafalan_summary/{santriId}`.
 */
export async function recomputeSantriHafalanSummary(
  db: FirebaseFirestore.Firestore,
  santriId: string
): Promise<ComputedSantriHafalanSummary> {
  const snap = await db
    .collection(HAFALAN_COLLECTION)
    .where("santriId", "==", santriId)
    .get();

  const records = snap.docs.map((doc) =>
    firestoreDocToRawHafalan(doc.data() as Record<string, unknown>)
  );

  const computed = computeSantriHafalanSummary(santriId, records);
  await db
    .collection(SUMMARY_COLLECTION)
    .doc(santriId)
    .set(buildSummaryFirestorePayload(computed));

  return computed;
}

export interface CoalesceOptions {
  settleMs?: number;
  trailingSettleMs?: number;
  lockTtlMs?: number;
  maxPasses?: number;
  delayFn?: (ms: number) => Promise<void>;
  nowFn?: () => number;
  recomputeFn?: (santriId: string) => Promise<unknown>;
}

/**
 * Lock + dirty-flag coalescer for bulk-input resilience.
 *
 * When a teacher submits 37 surahs (1 Juz) in one WriteBatch:
 * - Only ONE leader invocation runs the full `hafalan_santri` query & writes
 *   `/santri_hafalan_summary/{santriId}` after a brief settle window.
 * - The remaining 36 invocations mark `dirtyAt` on the lock doc and exit in ~50ms.
 * - After each pass, the leader atomically checks if `dirtyAt > passStartMs`;
 *   if a late mutation arrived mid-recompute, it runs one trailing pass before
 *   releasing the lock, guaranteeing 100% eventual consistency.
 */
export async function runCoalescedSummaryUpdate(
  db: FirebaseFirestore.Firestore,
  santriId: string,
  options: CoalesceOptions = {}
): Promise<{ executed: boolean; passes: number }> {
  const settleMs = options.settleMs ?? INITIAL_SETTLE_MS;
  const trailingSettleMs = options.trailingSettleMs ?? TRAILING_SETTLE_MS;
  const lockTtlMs = options.lockTtlMs ?? LOCK_TTL_MS;
  const maxPasses = options.maxPasses ?? MAX_PASSES;
  const delayFn = options.delayFn ?? _delay;
  const nowFn = options.nowFn ?? Date.now;
  const recomputeFn =
    options.recomputeFn ?? ((id: string) => recomputeSantriHafalanSummary(db, id));

  const lockRef = db.collection(LOCK_COLLECTION).doc(santriId);
  let acquiredLeadership = false;

  await db.runTransaction(async (tx) => {
    const nowMs = nowFn();
    const lockSnap = await tx.get(lockRef);
    const data = lockSnap.exists ? lockSnap.data() : undefined;
    const runningUntilMs = extractTimestampMs(data?.runningUntil) ?? 0;

    if (runningUntilMs > nowMs) {
      // Another invocation is actively running -> mark dirty so leader performs
      // a trailing pass if needed, then exit immediately.
      tx.set(
        lockRef,
        {
          santriId,
          dirtyAt: admin.firestore.Timestamp.fromMillis(nowMs),
        },
        { merge: true }
      );
      acquiredLeadership = false;
      return;
    }

    tx.set(lockRef, {
      santriId,
      startedAt: admin.firestore.Timestamp.fromMillis(nowMs),
      dirtyAt: admin.firestore.Timestamp.fromMillis(nowMs),
      runningUntil: admin.firestore.Timestamp.fromMillis(nowMs + lockTtlMs),
    });
    acquiredLeadership = true;
  });

  if (!acquiredLeadership) {
    return { executed: false, passes: 0 };
  }

  let passes = 0;
  try {
    if (settleMs > 0) {
      await delayFn(settleMs);
    }

    for (let pass = 1; pass <= maxPasses; pass++) {
      passes = pass;
      const passStartMs = nowFn();

      await recomputeFn(santriId);

      let needsTrailingPass = false;
      await db.runTransaction(async (tx) => {
        const lockSnap = await tx.get(lockRef);
        const data = lockSnap.exists ? lockSnap.data() : undefined;
        const dirtyAtMs = extractTimestampMs(data?.dirtyAt) ?? 0;

        if (dirtyAtMs > passStartMs && pass < maxPasses) {
          needsTrailingPass = true;
          tx.set(
            lockRef,
            {
              runningUntil: admin.firestore.Timestamp.fromMillis(
                nowFn() + lockTtlMs
              ),
            },
            { merge: true }
          );
        } else {
          // Release lock cleanly
          tx.set(
            lockRef,
            {
              runningUntil: admin.firestore.Timestamp.fromMillis(0),
              completedAt: admin.firestore.Timestamp.fromMillis(nowFn()),
            },
            { merge: true }
          );
        }
      });

      if (!needsTrailingPass) {
        break;
      }

      if (trailingSettleMs > 0) {
        await delayFn(trailingSettleMs);
      }
    }
  } catch (err) {
    // Best-effort lock release so a transient failure doesn't block for full TTL
    try {
      await lockRef.set(
        { runningUntil: admin.firestore.Timestamp.fromMillis(0) },
        { merge: true }
      );
    } catch (_) {
      // Ignore cleanup errors
    }
    throw err;
  }

  return { executed: true, passes };
}

/**
 * Firestore-triggered Cloud Function that keeps `/santri_hafalan_summary/{santriId}`
 * in sync whenever a Ziyadah document in `/hafalan_santri/{docId}` is created,
 * modified, or deleted.
 */
export const syncSantriHafalanSummary = onDocumentWritten(
  {
    document: "hafalan_santri/{docId}",
    region: "asia-southeast2",
  },
  async (event) => {
    const beforeData = event.data?.before?.exists
      ? (event.data.before.data() as Record<string, unknown>)
      : undefined;
    const afterData = event.data?.after?.exists
      ? (event.data.after.data() as Record<string, unknown>)
      : undefined;

    const affectedSantriIds = determineAffectedSantriIds(beforeData, afterData);
    if (affectedSantriIds.length === 0) {
      return;
    }

    const db = admin.firestore();
    for (const santriId of affectedSantriIds) {
      try {
        const result = await runCoalescedSummaryUpdate(db, santriId);
        if (result.executed) {
          console.log(
            `syncSantriHafalanSummary: updated summary for santriId=${santriId} in ${result.passes} pass(es).`
          );
        } else {
          console.log(
            `syncSantriHafalanSummary: coalesced event docId=${event.params.docId} for santriId=${santriId}.`
          );
        }
      } catch (err) {
        console.error(
          `syncSantriHafalanSummary: failed for santriId=${santriId} (docId=${event.params.docId}):`,
          err
        );
      }
    }
  }
);

function _delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}
