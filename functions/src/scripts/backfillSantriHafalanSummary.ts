/**
 * One-time idempotent CLI backfill script for `/santri_hafalan_summary/{santriId}`.
 *
 * Reads all `/santri` documents and all `/hafalan_santri` documents once via
 * Firebase Admin SDK, computes the exact summary using `computeSantriHafalanSummary`,
 * and writes `/santri_hafalan_summary/{santriId}` in chunked batches (<= 400 ops/batch).
 *
 * Usage:
 *   npm --prefix functions run backfill:summary -- --dry-run
 *   npm --prefix functions run backfill:summary
 *   npm --prefix functions run backfill:summary -- --project my-halaqoh
 *
 * Credentials:
 *   Uses standard Google Application Default Credentials (ADC):
 *   - `GOOGLE_APPLICATION_CREDENTIALS=/path/to/service-account.json`, OR
 *   - `gcloud auth application-default login`
 */

import * as admin from "firebase-admin";
import {
  computeSantriHafalanSummary,
  type ComputedSantriHafalanSummary,
  type RawHafalanRecord,
} from "../quranSummaryEngine";
import {
  buildSummaryFirestorePayload,
  firestoreDocToRawHafalan,
} from "../syncSantriHafalanSummary";

const SANTRI_COLLECTION = "santri";
const HAFALAN_COLLECTION = "hafalan_santri";
const SUMMARY_COLLECTION = "santri_hafalan_summary";
const DEFAULT_PROJECT_ID = "my-halaqoh";
const BATCH_CHUNK_SIZE = 400;

interface CliOptions {
  dryRun: boolean;
  projectId: string;
}

function parseCliArgs(argv: string[]): CliOptions {
  let dryRun = false;
  let projectId =
    process.env.GCLOUD_PROJECT ||
    process.env.GOOGLE_CLOUD_PROJECT ||
    DEFAULT_PROJECT_ID;

  for (let i = 0; i < argv.length; i++) {
    const arg = argv[i];
    if (arg === "--dry-run") {
      dryRun = true;
    } else if (arg === "--project" && argv[i + 1]) {
      projectId = argv[i + 1];
      i++;
    } else if (arg.startsWith("--project=")) {
      projectId = arg.slice("--project=".length);
    }
  }

  return { dryRun, projectId };
}

async function main(): Promise<void> {
  const startedAt = Date.now();
  const { dryRun, projectId } = parseCliArgs(process.argv.slice(2));

  console.log("=================================================================");
  console.log(" MyHalaqoh — Backfill /santri_hafalan_summary/{santriId}");
  console.log("=================================================================");
  console.log(` Project ID : ${projectId}`);
  console.log(` Mode       : ${dryRun ? "DRY RUN (no Firestore writes)" : "LIVE WRITE"}`);
  console.log("-----------------------------------------------------------------");

  if (!admin.apps.length) {
    admin.initializeApp({ projectId });
  }
  const db = admin.firestore();

  console.log("[1/4] Fetching /santri and /hafalan_santri collections...");
  const [santriSnap, hafalanSnap] = await Promise.all([
    db.collection(SANTRI_COLLECTION).get(),
    db.collection(HAFALAN_COLLECTION).get(),
  ]);

  const activeSantriIds = new Set<string>();
  const santriNameById = new Map<string, string>();
  for (const doc of santriSnap.docs) {
    activeSantriIds.add(doc.id);
    const nama = doc.data()?.nama;
    santriNameById.set(doc.id, typeof nama === "string" ? nama : doc.id);
  }

  console.log(
    `      Loaded ${santriSnap.size} santri docs and ${hafalanSnap.size} hafalan_santri docs.`
  );

  console.log("[2/4] Grouping hafalan_santri records by santriId...");
  const recordsBySantri = new Map<string, RawHafalanRecord[]>();
  const orphanSantriIds = new Set<string>();
  let orphanDocCount = 0;

  for (const doc of hafalanSnap.docs) {
    const raw = firestoreDocToRawHafalan(doc.data() as Record<string, unknown>);
    const sid = typeof raw.santriId === "string" ? raw.santriId.trim() : "";
    if (!sid) continue;

    if (!activeSantriIds.has(sid)) {
      orphanSantriIds.add(sid);
      orphanDocCount++;
      continue;
    }

    const list = recordsBySantri.get(sid);
    if (list) {
      list.push(raw);
    } else {
      recordsBySantri.set(sid, [raw]);
    }
  }

  if (orphanDocCount > 0) {
    console.log(
      `      Skipped ${orphanDocCount} orphan hafalan docs across ${orphanSantriIds.size} deleted santriId(s).`
    );
  }

  console.log("[3/4] Computing exact summaries for all active santri...");
  const summaries: ComputedSantriHafalanSummary[] = [];
  let santriWithHafalan = 0;
  let totalZiyadahDocs = 0;
  let totalCompletedJuzSum = 0;

  for (const santriId of activeSantriIds) {
    const records = recordsBySantri.get(santriId) ?? [];
    const summary = computeSantriHafalanSummary(santriId, records);
    summaries.push(summary);

    if (summary.totalMemorizedAyat > 0) santriWithHafalan++;
    totalZiyadahDocs += summary.totalZiyadahRecords;
    totalCompletedJuzSum += summary.completedJuzList.length;
  }

  console.log(
    `      Computed ${summaries.length} summaries | ${santriWithHafalan} santri with Ziyadah | ${totalZiyadahDocs} Ziyadah docs | ${totalCompletedJuzSum} total completed Juz.`
  );

  // Print top 5 sample summaries (highest memorized ayat) for quick visual inspection
  const samples = [...summaries]
    .sort((a, b) => b.totalMemorizedAyat - a.totalMemorizedAyat)
    .slice(0, 5);

  console.log("      Top sample summaries:");
  for (const s of samples) {
    const name = santriNameById.get(s.santriId) ?? s.santriId;
    const surahCount = Object.keys(s.memorizedSurahRanges).length;
    console.log(
      `        - ${s.santriId} (${name}): ayat=${s.totalMemorizedAyat}, ziyadahDocs=${s.totalZiyadahRecords}, completedJuz=[${s.completedJuzList.join(",")}], surahs=${surahCount}`
    );
  }

  if (dryRun) {
    const elapsedMs = Date.now() - startedAt;
    console.log("-----------------------------------------------------------------");
    console.log(`[4/4] DRY RUN complete in ${elapsedMs}ms. No documents were written.`);
    console.log("      Re-run without --dry-run to write to Firestore.");
    return;
  }

  console.log(
    `[4/4] Writing ${summaries.length} summary documents in batches of ${BATCH_CHUNK_SIZE}...`
  );
  let written = 0;
  for (let i = 0; i < summaries.length; i += BATCH_CHUNK_SIZE) {
    const chunk = summaries.slice(i, i + BATCH_CHUNK_SIZE);
    const batch = db.batch();
    for (const summary of chunk) {
      const ref = db.collection(SUMMARY_COLLECTION).doc(summary.santriId);
      batch.set(ref, buildSummaryFirestorePayload(summary));
    }
    await batch.commit();
    written += chunk.length;
    console.log(`      Committed ${written}/${summaries.length} documents.`);
  }

  const elapsedMs = Date.now() - startedAt;
  console.log("=================================================================");
  console.log(` DONE! Backfilled ${written} /santri_hafalan_summary docs in ${elapsedMs}ms.`);
  console.log("=================================================================");
}

main().catch((err: unknown) => {
  const message = err instanceof Error ? err.message : String(err);
  console.error("\nBackfill failed:", message);
  if (
    message.includes("Could not load the default credentials") ||
    message.includes("Unable to detect a Project Id") ||
    message.includes("default credentials")
  ) {
    console.error(
      "\nTip: Configure Google Application Default Credentials first via:\n" +
        "  1) gcloud auth application-default login\n" +
        "  OR\n" +
        "  2) $env:GOOGLE_APPLICATION_CREDENTIALS = 'C:\\path\\to\\service-account.json'\n"
    );
  }
  process.exit(1);
});
