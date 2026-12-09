import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";

/**
 * Callable Cloud Function allowing an authenticated regular Guru or Santri/Wali Santri
 * to delete their own account.
 *
 * Security invariants:
 * - Blocks super_admin, admin, and shared Guru Badal (isBadal === true) from self-deletion.
 * - Unlinks authUid and fcmToken from /guru and /santri.
 * - Recursively deletes /users/{uid}/devices/* and /users/{uid}.
 * - Revokes refresh tokens before deleting the Firebase Auth user.
 */
export const deleteOwnAccount = onCall({ region: "us-central1" }, async (request) => {
    if (!request.auth || !request.auth.uid) {
        throw new HttpsError("unauthenticated", "Endpoint ini mensyaratkan autentikasi.");
    }

    const uid = request.auth.uid;
    const db = admin.firestore();

    try {
        const userDocRef = db.collection("users").doc(uid);
        const userDoc = await userDocRef.get();

        if (userDoc.exists) {
            const userData = userDoc.data();
            const role = userData?.role;
            const linkedDocId = userData?.linkedDocId;

            // Block super_admin, admin, and shared Guru Badal accounts from self-deletion
            if (role === "super_admin" || role === "admin" || userData?.isBadal === true) {
                throw new HttpsError(
                    "permission-denied",
                    "Akun ini tidak dapat dihapus melalui fitur hapus akun mandiri."
                );
            }

            const batch = db.batch();

            // Unlink from guru if applicable
            if (role === "guru" && typeof linkedDocId === "string" && linkedDocId && !linkedDocId.includes("/")) {
                const guruRef = db.collection("guru").doc(linkedDocId);
                const guruDoc = await guruRef.get();
                if (guruDoc.exists) {
                    if (guruDoc.data()?.isBadal === true) {
                        throw new HttpsError(
                            "permission-denied",
                            "Akun Guru Badal tidak dapat dihapus melalui fitur hapus akun mandiri."
                        );
                    }
                    batch.update(guruRef, {
                        authUid: null,
                        fcmToken: null,
                        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                    });
                }
            }

            // Unlink from santri if applicable
            if (
                (role === "santri" || role === "wali_santri") &&
                typeof linkedDocId === "string" &&
                linkedDocId &&
                !linkedDocId.includes("/")
            ) {
                const santriRef = db.collection("santri").doc(linkedDocId);
                const santriDoc = await santriRef.get();
                if (santriDoc.exists) {
                    batch.update(santriRef, {
                        authUid: null,
                        fcmToken: null,
                        updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                    });
                }
            }

            // Safety sweep by authUid
            const guruMatches = await db.collection("guru").where("authUid", "==", uid).get();
            for (const doc of guruMatches.docs) {
                batch.update(doc.ref, {
                    authUid: null,
                    fcmToken: null,
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                });
            }

            const santriMatches = await db.collection("santri").where("authUid", "==", uid).get();
            for (const doc of santriMatches.docs) {
                batch.update(doc.ref, {
                    authUid: null,
                    fcmToken: null,
                    updatedAt: admin.firestore.FieldValue.serverTimestamp(),
                });
            }

            // Delete /users/{uid}/devices/* subcollection docs + /users/{uid}
            const devicesSnap = await userDocRef.collection("devices").get();
            for (const devDoc of devicesSnap.docs) {
                batch.delete(devDoc.ref);
            }
            batch.delete(userDocRef);

            await batch.commit();
        }

        // Revoke tokens & delete from Firebase Auth
        try {
            await admin.auth().revokeRefreshTokens(uid);
            await admin.auth().deleteUser(uid);
        } catch (authErr: any) {
            if (authErr.code !== "auth/user-not-found") {
                console.error(`Error deleting Auth user ${uid}:`, authErr);
                throw new HttpsError(
                    "internal",
                    "Gagal menghapus akun: gagal menghapus kredensial login."
                );
            }
        }

        return {
            success: true,
            message: "Akun Anda dan kredensial login berhasil dihapus.",
        };
    } catch (error: any) {
        console.error("Error in deleteOwnAccount:", error);
        if (error instanceof HttpsError) {
            throw error;
        }
        throw new HttpsError("internal", `Gagal menghapus akun: ${error.message}`);
    }
});
