import { describe, it } from "node:test";
import * as assert from "node:assert/strict";
import {
  determineAffectedSantriIds,
  runCoalescedSummaryUpdate,
} from "../syncSantriHafalanSummary";

/**
 * Minimal in-memory Firestore mock supporting `collection().doc().set()` and
 * serialized `runTransaction()` for deterministic coalescing unit tests.
 */
function createMockFirestore() {
  const store = new Map<string, Record<string, unknown>>();
  let txQueue = Promise.resolve();

  const makeDocRef = (path: string) => ({
    path,
    async set(data: Record<string, unknown>, opts?: { merge?: boolean }) {
      if (opts?.merge) {
        store.set(path, { ...(store.get(path) ?? {}), ...data });
      } else {
        store.set(path, { ...data });
      }
    },
  });

  const db = {
    _store: store,
    collection(col: string) {
      return {
        doc(id: string) {
          return makeDocRef(`${col}/${id}`);
        },
      };
    },
    runTransaction<T>(fn: (tx: unknown) => Promise<T>): Promise<T> {
      const next = txQueue.then(async () => {
        const staged = new Map<string, Record<string, unknown>>();
        const tx = {
          async get(ref: { path: string }) {
            const val = store.get(ref.path);
            return {
              exists: val !== undefined,
              data: () => (val ? { ...val } : undefined),
            };
          },
          set(
            ref: { path: string },
            data: Record<string, unknown>,
            opts?: { merge?: boolean }
          ) {
            const base = staged.get(ref.path) ?? store.get(ref.path) ?? {};
            staged.set(ref.path, opts?.merge ? { ...base, ...data } : { ...data });
          },
        };
        const result = await fn(tx);
        for (const [k, v] of staged.entries()) {
          store.set(k, v);
        }
        return result;
      });
      txQueue = next.then(
        () => undefined,
        () => undefined
      );
      return next;
    },
  };

  return db;
}

describe("determineAffectedSantriIds", () => {
  const baseZiyadah = {
    santriId: "santri_01",
    jenis: "ziyadah",
    surahId: 78,
    ayatMulai: 1,
    ayatSelesai: 20,
    tanggalSetoran: { toMillis: () => 1_700_000_000_000 },
  };

  const baseMurajaah = {
    santriId: "santri_01",
    jenis: "murajaah",
    surahId: 78,
    ayatMulai: 1,
    ayatSelesai: 20,
    tanggalSetoran: { toMillis: () => 1_700_000_000_000 },
  };

  it("skips Murajaah-only create, update, and delete (0 reads)", () => {
    assert.deepEqual(determineAffectedSantriIds(undefined, baseMurajaah), []);
    assert.deepEqual(
      determineAffectedSantriIds(baseMurajaah, { ...baseMurajaah, ayatSelesai: 40 }),
      []
    );
    assert.deepEqual(determineAffectedSantriIds(baseMurajaah, undefined), []);
  });

  it("skips non-summary metadata updates such as notifiedAt, isSynced, and scores", () => {
    const afterNotified = {
      ...baseZiyadah,
      notifiedAt: { toMillis: () => 1_700_000_010_000 },
      isSynced: true,
      nilaiKelancaran: 95,
      nilaiTajwid: 90,
    };
    assert.deepEqual(determineAffectedSantriIds(baseZiyadah, afterNotified), []);
  });

  it("returns affected santriId on Ziyadah create, edit, and delete", () => {
    assert.deepEqual(determineAffectedSantriIds(undefined, baseZiyadah), ["santri_01"]);
    assert.deepEqual(
      determineAffectedSantriIds(baseZiyadah, { ...baseZiyadah, ayatSelesai: 40 }),
      ["santri_01"]
    );
    assert.deepEqual(determineAffectedSantriIds(baseZiyadah, undefined), ["santri_01"]);
  });

  it("handles jenis switch between Ziyadah and Murajaah", () => {
    assert.deepEqual(determineAffectedSantriIds(baseZiyadah, baseMurajaah), ["santri_01"]);
    assert.deepEqual(determineAffectedSantriIds(baseMurajaah, baseZiyadah), ["santri_01"]);
  });

  it("returns both old and new santriId if a Ziyadah record is reassigned", () => {
    const reassigned = { ...baseZiyadah, santriId: "santri_02" };
    assert.deepEqual(determineAffectedSantriIds(baseZiyadah, reassigned).sort(), [
      "santri_01",
      "santri_02",
    ]);
  });

  it("filters out invalid or path-traversal santriId values", () => {
    assert.deepEqual(
      determineAffectedSantriIds(undefined, { ...baseZiyadah, santriId: "../evil" }),
      []
    );
    assert.deepEqual(
      determineAffectedSantriIds(undefined, { ...baseZiyadah, santriId: "" }),
      []
    );
  });
});

describe("runCoalescedSummaryUpdate", () => {
  it("coalesces 10 concurrent bulk-input events into 1 leader recompute pass", async () => {
    const mockDb = createMockFirestore();
    let now = 1_700_000_000_000;
    let recomputeCount = 0;

    // Leader yields during settle window so all 9 followers acquire tx while lock is held
    let releaseSettle!: () => void;
    const settleGate = new Promise<void>((resolve) => {
      releaseSettle = resolve;
    });

    const opts = {
      settleMs: 10,
      trailingSettleMs: 0,
      lockTtlMs: 15_000,
      nowFn: () => now,
      delayFn: async () => {
        await settleGate;
      },
      recomputeFn: async () => {
        recomputeCount++;
      },
    };

    const promises = Array.from({ length: 10 }, () =>
      runCoalescedSummaryUpdate(
        mockDb as unknown as FirebaseFirestore.Firestore,
        "santri_bulk",
        opts
      )
    );

    // Let all 10 transactions execute (1 acquires leadership, 9 mark dirty and exit)
    await new Promise((r) => setImmediate(r));
    // Advance clock before passStartMs so initial followers (dirtyAt <= passStartMs) don't force an extra pass
    now += 1_500;
    releaseSettle();

    const results = await Promise.all(promises);
    const leaders = results.filter((r) => r.executed);
    const followers = results.filter((r) => !r.executed);

    assert.equal(leaders.length, 1);
    assert.equal(leaders[0].passes, 1);
    assert.equal(followers.length, 9);
    assert.equal(recomputeCount, 1);
  });

  it("runs exactly 1 trailing pass when a late mutation arrives mid-recompute", async () => {
    const mockDb = createMockFirestore();
    let now = 1_700_000_000_000;
    let recomputeCount = 0;
    let lateFollowerResult: { executed: boolean; passes: number } | undefined;

    const result = await runCoalescedSummaryUpdate(
      mockDb as unknown as FirebaseFirestore.Firestore,
      "santri_trailing",
      {
        settleMs: 0,
        trailingSettleMs: 0,
        lockTtlMs: 15_000,
        nowFn: () => now,
        delayFn: async () => undefined,
        recomputeFn: async () => {
          recomputeCount++;
          if (recomputeCount === 1) {
            // Simulate a late write arriving AFTER passStartMs while pass 1 is running
            now += 500;
            lateFollowerResult = await runCoalescedSummaryUpdate(
              mockDb as unknown as FirebaseFirestore.Firestore,
              "santri_trailing",
              {
                settleMs: 0,
                trailingSettleMs: 0,
                lockTtlMs: 15_000,
                nowFn: () => now,
                delayFn: async () => undefined,
                recomputeFn: async () => {
                  recomputeCount++;
                },
              }
            );
          }
        },
      }
    );

    assert.deepEqual(lateFollowerResult, { executed: false, passes: 0 });
    assert.deepEqual(result, { executed: true, passes: 2 });
    assert.equal(recomputeCount, 2);

    // Lock must be released (runningUntil == 0)
    const lockDoc = mockDb._store.get("_hafalan_summary_locks/santri_trailing");
    assert.ok(lockDoc);
    const runningUntil = lockDoc.runningUntil as { toMillis: () => number };
    assert.equal(runningUntil.toMillis(), 0);
  });

  it("releases lock best-effort if recompute throws", async () => {
    const mockDb = createMockFirestore();

    await assert.rejects(
      () =>
        runCoalescedSummaryUpdate(
          mockDb as unknown as FirebaseFirestore.Firestore,
          "santri_err",
          {
            settleMs: 0,
            nowFn: () => 1_700_000_000_000,
            delayFn: async () => undefined,
            recomputeFn: async () => {
              throw new Error("Firestore transient failure");
            },
          }
        ),
      /Firestore transient failure/
    );

    const lockDoc = mockDb._store.get("_hafalan_summary_locks/santri_err");
    assert.ok(lockDoc);
    const runningUntil = lockDoc.runningUntil as { toMillis: () => number };
    assert.equal(runningUntil.toMillis(), 0);
  });
});
