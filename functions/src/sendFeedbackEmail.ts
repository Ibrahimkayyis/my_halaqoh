import { onDocumentCreated } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";

const DEVELOPER_FEEDBACK_EMAIL = "myhalaqoh.luqim@gmail.com";
const ALLOWED_STORAGE_PREFIX = "https://firebasestorage.googleapis.com/v0/b/my-halaqoh.firebasestorage.app/o/";

function escapeHtml(raw: unknown): string {
    return String(raw ?? "")
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
}

/**
 * Server-side Firestore trigger that enqueues HTML-escaped feedback notification emails
 * into /mail/{docId} for the 'Trigger Email from Firestore' extension.
 *
 * Replaces direct untrusted client writes to /mail (eliminating HTML injection & spam).
 */
export const sendFeedbackEmail = onDocumentCreated(
    {
        document: "feedback/{docId}",
        region: "asia-southeast2",
    },
    async (event) => {
        const snap = event.data;
        if (!snap) return;

        const data = snap.data();
        if (!data) return;

        const feedbackId = event.params.docId;
        const category = String(data.category ?? "saran").toUpperCase();
        const title = String(data.title ?? "");
        const description = String(data.description ?? "");
        const userName = String(data.userName ?? "");
        const userRole = String(data.userRole ?? "");
        const userIdentifier = String(data.userIdentifier ?? "");
        const userId = String(data.userId ?? "");
        const appVersion = String(data.appVersion ?? "");
        const deviceModel = String(data.deviceModel ?? "");
        const osVersion = String(data.osVersion ?? "");

        const rawUrls: string[] = Array.isArray(data.attachmentUrls)
            ? data.attachmentUrls.filter(
                (u): u is string => typeof u === "string" && u.startsWith(ALLOWED_STORAGE_PREFIX)
            )
            : [];

        const attachmentsHtml = rawUrls.length === 0
            ? "<p><em>Tidak ada lampiran gambar.</em></p>"
            : `<ul>${rawUrls.map((u) => `<li><a href="${escapeHtml(u)}">${escapeHtml(u)}</a></li>`).join("")}</ul>`;

        const htmlContent = `
<h2>[MyHalaqoh Feedback] ${escapeHtml(category)}</h2>
<p><strong>Judul:</strong> ${escapeHtml(title)}</p>
<p><strong>Deskripsi:</strong></p>
<blockquote style="background:#f4f4f4;padding:12px;border-left:4px solid #115D69;">
${escapeHtml(description).replace(/\n/g, "<br/>")}
</blockquote>
<hr/>
<h3>Informasi Pengirim</h3>
<ul>
  <li><strong>Nama:</strong> ${escapeHtml(userName)}</li>
  <li><strong>Role:</strong> ${escapeHtml(userRole)}</li>
  <li><strong>NIP / NIS:</strong> ${escapeHtml(userIdentifier)}</li>
  <li><strong>User ID:</strong> ${escapeHtml(userId)}</li>
</ul>
<h3>Informasi Teknis Perangkat</h3>
<ul>
  <li><strong>Aplikasi:</strong> MyHalaqoh v${escapeHtml(appVersion)}</li>
  <li><strong>Perangkat:</strong> ${escapeHtml(deviceModel)}</li>
  <li><strong>OS:</strong> ${escapeHtml(osVersion)}</li>
  <li><strong>Feedback ID:</strong> ${escapeHtml(feedbackId)}</li>
</ul>
<h3>Lampiran</h3>
${attachmentsHtml}
`;

        const textContent = [
            `[MyHalaqoh Feedback] ${category}`,
            `Judul: ${title}`,
            "",
            "Deskripsi:",
            description,
            "",
            "---",
            `Pengirim: ${userName} (${userRole} - ${userIdentifier})`,
            `Perangkat: ${deviceModel} | ${osVersion}`,
            `App: v${appVersion}`,
            `Feedback ID: ${feedbackId}`,
            `Lampiran: ${rawUrls.join(", ")}`,
        ].join("\n");

        try {
            await admin.firestore().collection("mail").doc(feedbackId).set({
                to: DEVELOPER_FEEDBACK_EMAIL,
                message: {
                    subject: `[MyHalaqoh Feedback] [${category}] ${title}`.slice(0, 300),
                    text: textContent.slice(0, 10000),
                    html: htmlContent.slice(0, 20000),
                },
                createdAt: admin.firestore.FieldValue.serverTimestamp(),
                feedbackId,
                status: "pending",
            });
        } catch (err) {
            console.error(`sendFeedbackEmail: failed to enqueue mail for ${feedbackId}:`, err);
        }
    }
);
