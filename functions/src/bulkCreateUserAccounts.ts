import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";

const ALLOWED_PROVISION_ROLES = new Set(["guru", "santri"]);
const MAX_BATCH_SIZE = 100;
const CHUNK_SIZE = 10;

/**
 * Creates multiple Firebase Auth accounts and their corresponding Firestore metadata documents in bulk.
 *
 * Security invariants:
 * - Only callers with role 'admin' or 'super_admin' may invoke.
 * - Strict role allowlist: ONLY 'guru' and 'santri' may be provisioned (blocks admin -> super_admin escalation).
 * - Batch size capped at 100 items and processed in bounded chunks of 10.
 * - Existing /users/{uid} accounts (especially admin/super_admin) are never overwritten.
 */
export const bulkCreateUserAccounts = onCall({ region: "us-central1" }, async (request) => {
    if (!request.auth || !request.auth.uid) {
        throw new HttpsError("unauthenticated", "Endpoint ini mensyaratkan autentikasi.");
    }

    // Check if the caller is an Admin or Super Admin
    const callerMeta = await admin.firestore().collection("users").doc(request.auth.uid).get();
    const callerRole = callerMeta.exists ? callerMeta.data()?.role : null;
    if (!callerMeta.exists || (callerRole !== "admin" && callerRole !== "super_admin")) {
        throw new HttpsError("permission-denied", "Hanya administrator yang bisa membuat akun bulk.");
    }

    const users = request.data?.users;

    if (!users || !Array.isArray(users)) {
        throw new HttpsError("invalid-argument", "Data users tidak valid (harus berupa array).");
    }

    if (users.length === 0 || users.length > MAX_BATCH_SIZE) {
        throw new HttpsError(
            "invalid-argument",
            `Jumlah users harus antara 1 sampai ${MAX_BATCH_SIZE}.`
        );
    }

    const db = admin.firestore();
    const now = admin.firestore.FieldValue.serverTimestamp();

    const processSingleUser = async (rawUser: unknown) => {
        try {
            if (!rawUser || typeof rawUser !== "object") {
                return { success: false, reason: "invalid_item" };
            }

            const user = rawUser as Record<string, unknown>;
            const identifier = typeof user.identifier === "string" ? user.identifier.trim() : "";
            const name = typeof user.name === "string" ? user.name.trim() : "";
            const role = typeof user.role === "string" ? user.role.trim() : "";
            const program = typeof user.program === "string" ? user.program.trim() : "R";
            const kelas = typeof user.kelas === "string" ? user.kelas.trim() : "7";
            const phone = typeof user.phone === "string" ? user.phone.trim() : null;

            if (!identifier || !name || !ALLOWED_PROVISION_ROLES.has(role)) {
                return { success: false, reason: "invalid_role_or_fields" };
            }

            const email = `${identifier}@myhalaqoh.app`;
            const password = "generasi554";

            // 1. Create or Fetch User in Firebase Auth
            let userRecord: admin.auth.UserRecord;
            try {
                userRecord = await admin.auth().createUser({
                    email: email,
                    password: password,
                    displayName: name,
                });
            } catch (authErr: any) {
                if (authErr.code === "auth/email-already-exists") {
                    userRecord = await admin.auth().getUserByEmail(email);

                    // Never overwrite any existing /users/{uid} record
                    const existingUserDoc = await db.collection("users").doc(userRecord.uid).get();
                    if (existingUserDoc.exists) {
                        console.log(`User ${identifier} already exists in /users, skipping.`);
                        return { success: false, reason: "already_exists" };
                    }
                } else {
                    throw authErr;
                }
            }

            // 2. Prepare Firestore Batch using batch.create() to guarantee no silent overwrites
            const batch = db.batch();
            const collectionName = role === "santri" ? "santri" : "guru";
            const docRef = db.collection(collectionName).doc();

            batch.create(db.collection("users").doc(userRecord.uid), {
                identifier: identifier,
                displayName: name,
                role: role,
                programType: program || null,
                linkedDocId: docRef.id,
                createdAt: now,
            });

            if (role === "santri") {
                batch.create(docRef, {
                    nis: identifier,
                    nama: name,
                    kelas: kelas || "7",
                    program: program || "R",
                    profilePicture: null,
                    halaqohId: null,
                    waliSantri: null,
                    authUid: userRecord.uid,
                    isAlumni: false,
                    createdAt: now,
                    updatedAt: now,
                });
            } else {
                batch.create(docRef, {
                    nip: identifier,
                    nama: name,
                    phone: phone || null,
                    program: program || "R",
                    profilePicture: null,
                    authUid: userRecord.uid,
                    isBadal: false,
                    createdAt: now,
                    updatedAt: now,
                });
            }

            await batch.commit();
            return { success: true };
        } catch (error: any) {
            console.error("Error creating bulk user:", error);
            return { success: false, reason: "error", message: error.message || String(error) };
        }
    };

    // Process users in bounded chunks
    const results: Array<{ success: boolean }> = [];
    for (let i = 0; i < users.length; i += CHUNK_SIZE) {
        const chunk = users.slice(i, i + CHUNK_SIZE);
        const chunkResults = await Promise.all(chunk.map((u) => processSingleUser(u)));
        results.push(...chunkResults);
    }

    let successCount = 0;
    let failCount = 0;
    for (const res of results) {
        if (res.success) {
            successCount++;
        } else {
            failCount++;
        }
    }

    return {
        success: true,
        successCount,
        failCount,
    };
});
