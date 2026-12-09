import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";

const DOC_ID_RE = /^[A-Za-z0-9_-]{1,128}$/;

/**
 * Creates a new Firebase Auth account, a corresponding Firestore /users metadata
 * document, AND (for role=santri) the /santri/{linkedDocId} document.
 *
 * Security invariants:
 * - Only 'admin' or 'super_admin' callers may invoke.
 * - Strict role allowlist: ONLY 'guru' and 'santri'.
 * - Strict single-segment validation on linkedDocId (no '/' or path injection).
 * - Rejects email collisions ('auth/email-already-exists') instead of overwriting existing /users/{uid}.
 * - Uses batch.create() so existing /users or /santri documents cannot be silently overwritten.
 */
export const createUserAccount = onCall({ region: "us-central1" }, async (request) => {
    if (!request.auth || !request.auth.uid) {
        throw new HttpsError("unauthenticated", "Endpoint ini mensyaratkan autentikasi.");
    }

    const db = admin.firestore();

    // Check if the caller is an Admin or Super Admin
    const callerMeta = await db.collection("users").doc(request.auth.uid).get();
    const callerRole = callerMeta.exists ? callerMeta.data()?.role : null;
    if (!callerMeta.exists || (callerRole !== "admin" && callerRole !== "super_admin")) {
        throw new HttpsError("permission-denied", "Hanya administrator yang bisa membuat akun.");
    }

    const {
        identifier,
        name,
        role,
        program,
        linkedDocId,
        kelas,
        profilePicture,
        createdAt,
    } = request.data ?? {};

    if (
        typeof identifier !== "string" || !identifier.trim() ||
        typeof name !== "string" || !name.trim() ||
        typeof role !== "string" ||
        typeof linkedDocId !== "string" || !DOC_ID_RE.test(linkedDocId)
    ) {
        throw new HttpsError(
            "invalid-argument",
            "Data parameter tidak lengkap atau format tidak valid (identifier, name, role, linkedDocId dibutuhkan)."
        );
    }

    if (!["guru", "santri"].includes(role)) {
        throw new HttpsError("invalid-argument", "Role tidak valid. Harus berupa guru atau santri.");
    }

    if (role === "santri") {
        if (typeof kelas !== "string" || !kelas.trim() || typeof program !== "string" || !program.trim()) {
            throw new HttpsError("invalid-argument", "Field kelas dan program wajib diisi untuk santri.");
        }
    }

    const cleanIdentifier = identifier.trim();
    const cleanName = name.trim();
    const email = `${cleanIdentifier}@myhalaqoh.app`;
    const password = "generasi554";
    const now = admin.firestore.FieldValue.serverTimestamp();

    try {
        // 1. Create new User in Firebase Auth (never silently hijack an existing email)
        const userRecord = await admin.auth().createUser({
            email: email,
            password: password,
            displayName: cleanName,
        });

        const batch = db.batch();

        // 2. Create /users metadata document (fails if already exists)
        batch.create(db.collection("users").doc(userRecord.uid), {
            identifier: cleanIdentifier,
            displayName: cleanName,
            role: role,
            programType: typeof program === "string" && program.trim() ? program.trim() : null,
            linkedDocId: linkedDocId,
            createdAt: now,
        });

        // 3. For role=santri, also create the /santri/{linkedDocId} document atomically
        if (role === "santri") {
            const santriCreatedAt = typeof createdAt === "number" && Number.isFinite(createdAt)
                ? admin.firestore.Timestamp.fromMillis(createdAt)
                : now;

            batch.create(db.collection("santri").doc(linkedDocId), {
                nis: cleanIdentifier,
                nama: cleanName,
                kelas: kelas.trim(),
                program: program.trim(),
                profilePicture: typeof profilePicture === "string" ? profilePicture : null,
                halaqohId: null,
                waliSantri: null,
                authUid: userRecord.uid,
                isAlumni: false,
                createdAt: santriCreatedAt,
                updatedAt: santriCreatedAt,
            });
        }

        // 4. Commit atomically
        await batch.commit();

        return {
            success: true,
            uid: userRecord.uid,
            message: "Akun berhasil dibuat.",
        };
    } catch (error: any) {
        console.error("Error creating user account:", error);

        if (error instanceof HttpsError) throw error;

        if (error.code === "auth/email-already-exists") {
            throw new HttpsError("already-exists", "Akun dengan ID tersebut sudah ada di sistem.");
        }
        if (error.code === 6 || error.code === "already-exists") {
            throw new HttpsError("already-exists", "Dokumen akun atau profil dengan ID tersebut sudah ada.");
        }

        throw new HttpsError("internal", `Gagal membuat akun: ${error.message}`);
    }
});
