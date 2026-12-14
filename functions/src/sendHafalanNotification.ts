import { onDocumentWritten } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";
import { isValidDocId, MAX_DEVICES_PER_USER, sendEachChunked } from "./fcmUtils";

/**
 * Firestore-triggered Cloud Function that sends ONE consolidated FCM push
 * notification per Guru submission (not per surah!) to Wali Santri when a
 * hafalan (memorization) session is saved or synced to Firestore.
 *
 * Trigger: Any write (create or update) on /hafalan_santri/{docId}
 * Region: asia-southeast2 (Jakarta) — matches all existing project functions
 *
 * Per-submission coalescing & deduplication strategy:
 *   1. Exits immediately if `notifiedAt` is already set on the document.
 *   2. Acquires an atomic Firestore transaction lock on
 *      `/_hafalan_notif_locks/{santriId}_{jenis}_{tanggalSetoranMs}` so that
 *      when a Guru submits 1+ Juz (37+ surahs) in one WriteBatch, EXACTLY ONE
 *      invocation dispatches a push notification.
 *   3. The winning invocation waits briefly (1500ms) for any sibling docs to
 *      become queryable, gathers all un-notified docs belonging to the same
 *      submission, formats either a single-surah or multi-surah summary
 *      notification, dispatches it once, and marks `notifiedAt` on ALL sibling
 *      docs in a single WriteBatch.
 */
export const sendHafalanNotification = onDocumentWritten(
  {
    document: "hafalan_santri/{docId}",
    region: "asia-southeast2",
  },
  async (event) => {
    // ── Guard: ignore deletions ─────────────────────────────────────────────
    const afterSnap = event.data?.after;
    if (!afterSnap || !afterSnap.exists) {
      console.log("sendHafalanNotification: document deleted — skipping.");
      return;
    }

    const afterData = afterSnap.data();
    if (!afterData) return;

    // ── Guard: deduplication — skip if already notified ────────────────────
    if (afterData.notifiedAt) {
      console.log(
        `sendHafalanNotification: docId=${event.params.docId} already notified — skipping.`
      );
      return;
    }

    const db = admin.firestore();
    const messaging = admin.messaging();

    // ── Resolve hafalan metadata ────────────────────────────────────────────
    const santriId: string = afterData.santriId ?? "";
    const jenis: string = afterData.jenis ?? "";
    const surahName: string = afterData.surahName ?? "";
    const ayatMulai: number = afterData.ayatMulai ?? 0;
    const ayatSelesai: number = afterData.ayatSelesai ?? 0;
    const juz: number = afterData.juz ?? 0;
    const tanggalSetoran: FirebaseFirestore.Timestamp = afterData.tanggalSetoran;

    if (!isValidDocId(santriId) || !jenis || !surahName || !tanggalSetoran) {
      console.error(
        `sendHafalanNotification: docId=${event.params.docId} — missing required fields (santriId, jenis, surahName, tanggalSetoran). Aborting.`
      );
      return;
    }

    // ── Step 0: Atomic per-submission coalescing lock ───────────────────────
    // All surah docs created in one submission share the same santriId, jenis,
    // and tanggalSetoran timestamp. Only one invocation wins the lock and sends
    // the consolidated notification.
    const tanggalMs = tanggalSetoran.toMillis();
    const safeJenis = jenis.trim().toLowerCase().replace(/[^a-z0-9_-]/g, "");
    const lockId = `${santriId}_${safeJenis}_${tanggalMs}`;
    const lockRef = db.collection("_hafalan_notif_locks").doc(lockId);

    let acquiredLock = false;
    let lockAlreadyCompleted = false;
    try {
      await db.runTransaction(async (tx) => {
        const lockSnap = await tx.get(lockRef);
        if (lockSnap.exists) {
          acquiredLock = false;
          lockAlreadyCompleted = Boolean(lockSnap.data()?.completedAt);
          return;
        }
        tx.create(lockRef, {
          santriId,
          jenis,
          tanggalMs,
          leaderDocId: event.params.docId,
          createdAt: admin.firestore.FieldValue.serverTimestamp(),
        });
        acquiredLock = true;
      });
    } catch (lockErr) {
      console.warn(
        `sendHafalanNotification: lock contention for ${lockId} (docId=${event.params.docId}):`,
        lockErr
      );
      return;
    }

    if (!acquiredLock) {
      // Another invocation already owns notification dispatch for this submission.
      // If the leader already finished batch-marking siblings (e.g. slow legacy
      // sequential client), mark this late sibling's notifiedAt silently.
      if (lockAlreadyCompleted) {
        try {
          await afterSnap.ref.update({
            notifiedAt: admin.firestore.FieldValue.serverTimestamp(),
          });
        } catch (_) {
          // Non-fatal
        }
      }
      console.log(
        `sendHafalanNotification: docId=${event.params.docId} coalesced under lock ${lockId} — skipping duplicate push.`
      );
      return;
    }

    // Brief coalescing window so sibling docs from the same submission are
    // committed and visible before we build the summary notification.
    await _delay(1500);

    // ── Gather all un-notified sibling docs from the same submission ────────
    type SiblingRecord = {
      ref: FirebaseFirestore.DocumentReference;
      surahId: number;
      surahName: string;
      ayatMulai: number;
      ayatSelesai: number;
      juz: number;
    };

    const siblings: SiblingRecord[] = [];
    const seenDocIds = new Set<string>();

    try {
      // Uses existing composite index (santriId ASC, createdAt DESC)
      const recentSnap = await db
        .collection("hafalan_santri")
        .where("santriId", "==", santriId)
        .orderBy("createdAt", "desc")
        .limit(120)
        .get();

      for (const doc of recentSnap.docs) {
        const data = doc.data();
        if (data.notifiedAt) continue;
        if (data.jenis !== jenis) continue;
        const docTanggal: FirebaseFirestore.Timestamp | undefined =
          data.tanggalSetoran;
        if (!docTanggal || docTanggal.toMillis() !== tanggalMs) continue;

        seenDocIds.add(doc.id);
        siblings.push({
          ref: doc.ref,
          surahId: typeof data.surahId === "number" ? data.surahId : 0,
          surahName: String(data.surahName ?? ""),
          ayatMulai: typeof data.ayatMulai === "number" ? data.ayatMulai : 0,
          ayatSelesai: typeof data.ayatSelesai === "number" ? data.ayatSelesai : 0,
          juz: typeof data.juz === "number" ? data.juz : 0,
        });
      }
    } catch (queryErr) {
      console.warn(
        `sendHafalanNotification: sibling query failed for lock=${lockId}, falling back to triggering doc:`,
        queryErr
      );
    }

    if (!seenDocIds.has(afterSnap.id)) {
      siblings.push({
        ref: afterSnap.ref,
        surahId: typeof afterData.surahId === "number" ? afterData.surahId : 0,
        surahName,
        ayatMulai,
        ayatSelesai,
        juz,
      });
    }

    siblings.sort((a, b) => a.surahId - b.surahId);
    const siblingRefs = siblings.map((s) => s.ref);
    const tanggalStr = _formatDate(tanggalSetoran.toDate());

    // ── Step 1: Fetch /santri/{santriId} to get authUid ────────────────────
    let authUid: string | undefined;
    try {
      const santriSnap = await db.collection("santri").doc(santriId).get();
      if (!santriSnap.exists) {
        console.warn(
          `sendHafalanNotification: santriId=${santriId} not found in Firestore.`
        );
        await _markAllNotifiedAndCompleteLock(db, siblingRefs, lockRef);
        return;
      }
      authUid = santriSnap.data()?.authUid;
    } catch (e) {
      console.error(
        `sendHafalanNotification: failed to fetch santri (${santriId}):`,
        e
      );
      await _releaseLock(lockRef);
      return;
    }

    if (!isValidDocId(authUid)) {
      console.warn(
        `sendHafalanNotification: santriId=${santriId} has no authUid — Wali Santri account not yet created.`
      );
      await _markAllNotifiedAndCompleteLock(db, siblingRefs, lockRef);
      return;
    }

    // ── Step 2: Fetch all FCM tokens for authUid (multi-device support) ────
    const fcmTokens = await _resolveUserFcmTokens(db, authUid);
    if (fcmTokens.length === 0) {
      console.info(
        `sendHafalanNotification: users/${authUid} has no active FCM tokens — marking notified.`
      );
      await _markAllNotifiedAndCompleteLock(db, siblingRefs, lockRef);
      return;
    }

    // ── Step 3: Build single or consolidated multi-surah FCM payload ────────
    let notifTitle: string;
    let notifBody: string;
    let dataSurahName: string;
    let dataJuz: string;

    if (siblings.length === 1) {
      const single = siblings[0];
      notifTitle = `📖 Hafalan ${jenis} — ${single.surahName}`;
      notifBody = `${tanggalStr} · Ayat ${single.ayatMulai}–${single.ayatSelesai} · Juz ${single.juz}`;
      dataSurahName = single.surahName;
      dataJuz = String(single.juz);
    } else {
      const firstSurah = siblings[0].surahName;
      const lastSurah = siblings[siblings.length - 1].surahName;
      const juzList = Array.from(
        new Set(siblings.map((s) => s.juz).filter((j) => j > 0))
      ).sort((a, b) => a - b);
      const juzStr = juzList.length > 0 ? juzList.join(", ") : String(juz);

      notifTitle = `📖 Hafalan ${jenis} — ${siblings.length} Surat`;
      notifBody = `${tanggalStr} · ${firstSurah} – ${lastSurah} · Juz ${juzStr}`;
      dataSurahName = `${firstSurah} – ${lastSurah}`;
      dataJuz = juzStr;
    }

    const messages: admin.messaging.TokenMessage[] = fcmTokens.map((token) => ({
      token: token,
      notification: {
        title: notifTitle,
        body: notifBody,
      },
      // Structured data payload for the Flutter app to handle taps
      data: {
        type: "hafalan",
        santriId: santriId,
        jenis: jenis,
        surahName: dataSurahName,
        surahCount: String(siblings.length),
        ayatMulai: String(siblings[0].ayatMulai),
        ayatSelesai: String(siblings[siblings.length - 1].ayatSelesai),
        juz: dataJuz,
        tanggalSetoran: tanggalSetoran.toDate().toISOString(),
      },
      android: {
        priority: "high",
        notification: {
          channelId: "my_halaqoh_hafalan",
          sound: "default",
          color: "#2E7D32",
        },
      },
      apns: {
        payload: {
          aps: {
            sound: "default",
            badge: 1,
            contentAvailable: true,
          },
        },
        headers: {
          "apns-priority": "10",
        },
      },
    }));

    try {
      const batchResponse = await sendEachChunked(messaging, messages);

      console.log(
        `sendHafalanNotification: lock=${lockId} (${siblings.length} surah) — sent ${batchResponse.successCount}/${messages.length} notifications. Failures: ${batchResponse.failureCount}.`
      );

      batchResponse.responses.forEach((resp, idx) => {
        if (!resp.success) {
          const errorCode = resp.error?.code ?? "unknown";
          const token = messages[idx].token;
          console.warn(
            `sendHafalanNotification: failed for token ${token?.substring(0, 20)}... — error: ${errorCode}`
          );
        }
      });
    } catch (e) {
      console.error(
        `sendHafalanNotification: FCM sendEach failed for lock=${lockId}:`,
        e
      );
      // Release lock so retry can re-attempt dispatch
      await _releaseLock(lockRef);
      return;
    }

    // ── Step 4: Batch-mark all sibling docs as notified in 1 WriteBatch ─────
    await _markAllNotifiedAndCompleteLock(db, siblingRefs, lockRef);
  }
);

// ── Helpers ─────────────────────────────────────────────────────────────────

function _delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}

async function _releaseLock(
  lockRef: FirebaseFirestore.DocumentReference
): Promise<void> {
  try {
    await lockRef.delete();
  } catch (e) {
    console.warn("sendHafalanNotification: failed to release lock:", e);
  }
}

async function _markAllNotifiedAndCompleteLock(
  db: FirebaseFirestore.Firestore,
  refs: FirebaseFirestore.DocumentReference[],
  lockRef: FirebaseFirestore.DocumentReference
): Promise<void> {
  const BATCH_LIMIT = 450;
  try {
    for (let i = 0; i < refs.length; i += BATCH_LIMIT) {
      const chunk = refs.slice(i, i + BATCH_LIMIT);
      const batch = db.batch();
      for (const ref of chunk) {
        batch.update(ref, {
          notifiedAt: admin.firestore.FieldValue.serverTimestamp(),
        });
      }
      if (i + BATCH_LIMIT >= refs.length) {
        batch.set(
          lockRef,
          { completedAt: admin.firestore.FieldValue.serverTimestamp() },
          { merge: true }
        );
      }
      await batch.commit();
    }
    if (refs.length === 0) {
      await lockRef.set(
        { completedAt: admin.firestore.FieldValue.serverTimestamp() },
        { merge: true }
      );
    }
  } catch (e) {
    console.error(
      "sendHafalanNotification: failed to batch-mark notifiedAt:",
      e
    );
  }
}

// ── Formatting helpers ──────────────────────────────────────────────────────

/**
 * Formats a JS Date object as a long Indonesian date string.
 * Example: "Senin, 28 April 2026"
 */
function _formatDate(date: Date): string {
  return date.toLocaleDateString("id-ID", {
    weekday: "long",
    day: "numeric",
    month: "long",
    year: "numeric",
  });
}

/**
 * Resolves all active FCM tokens for a user.
 * Queries /users/{authUid}/devices for active, non-terminated devices,
 * with fallback to /users/{authUid}.fcmToken.
 */
async function _resolveUserFcmTokens(
  db: FirebaseFirestore.Firestore,
  authUid: string
): Promise<string[]> {
  const tokens = new Set<string>();

  try {
    const devicesSnap = await db
      .collection("users")
      .doc(authUid)
      .collection("devices")
      .limit(MAX_DEVICES_PER_USER)
      .get();

    for (const doc of devicesSnap.docs) {
      const data = doc.data();
      if (data.isTerminated === true) continue;
      if (data.fcmToken && typeof data.fcmToken === "string" && data.fcmToken.trim().length > 0) {
        tokens.add(data.fcmToken.trim());
      }
    }
  } catch (err) {
    console.warn(`_resolveUserFcmTokens: error reading devices for ${authUid}:`, err);
  }

  if (tokens.size === 0) {
    try {
      const userSnap = await db.collection("users").doc(authUid).get();
      if (userSnap.exists) {
        const rootToken = userSnap.data()?.fcmToken;
        if (rootToken && typeof rootToken === "string" && rootToken.trim().length > 0) {
          tokens.add(rootToken.trim());
        }
      }
    } catch (err) {
      console.warn(`_resolveUserFcmTokens: error reading user doc for ${authUid}:`, err);
    }
  }

  return Array.from(tokens);
}
