import { onCall, HttpsError } from "firebase-functions/v2/https";
import * as admin from "firebase-admin";

/**
 * Resets the password of a given user (by uid).
 *
 * Security invariants:
 * - Only callers with role 'admin' or 'super_admin' may invoke.
 * - 'admin' callers may ONLY reset passwords for 'guru' and 'santri' accounts (never 'super_admin' or peer 'admin').
 * - 'super_admin' callers may reset 'admin', 'guru', and 'santri' accounts (never another 'super_admin').
 * - Revokes refresh tokens and terminates all active /users/{uid}/devices/* entries to stop PII push leaks.
 */
export const resetUserPassword = onCall({ region: "us-central1" }, async (request) => {
    if (!request.auth || !request.auth.uid) {
        throw new HttpsError("unauthenticated", "Endpoint ini mensyaratkan autentikasi.");
    }

    const db = admin.firestore();

    // Check if the caller is an Admin or Super Admin
    const callerMeta = await db.collection("users").doc(request.auth.uid).get();
    const callerRole = callerMeta.exists ? callerMeta.data()?.role : null;
    if (!callerMeta.exists || (callerRole !== "admin" && callerRole !== "super_admin")) {
        throw new HttpsError("permission-denied", "Hanya administrator yang bisa melakukan reset password.");
    }

    const rawUid = request.data?.uid;
    const rawNewPassword = request.data?.newPassword;

    if (typeof rawUid !== "string" || !rawUid.trim() || rawUid.includes("/")) {
        throw new HttpsError("invalid-argument", "Parameter uid tidak valid.");
    }
    const uid = rawUid.trim();

    if (rawNewPassword !== undefined && rawNewPassword !== null && typeof rawNewPassword !== "string") {
        throw new HttpsError("invalid-argument", "Format password tidak valid.");
    }

    // Default password to 'generasi554' if not provided
    const finalPassword = (typeof rawNewPassword === "string" && rawNewPassword.length > 0)
        ? rawNewPassword
        : "generasi554";

    if (finalPassword.length < 6) {
        throw new HttpsError("invalid-argument", "Password minimal 6 karakter.");
    }

    // Enforce target role boundary
    const targetRef = db.collection("users").doc(uid);
    const targetMeta = await targetRef.get();
    if (!targetMeta.exists) {
        throw new HttpsError("not-found", "Metadata akun target tidak ditemukan.");
    }

    const targetRole = targetMeta.data()?.role;
    if (
        targetRole === "super_admin" ||
        (callerRole === "admin" && !["guru", "santri"].includes(targetRole))
    ) {
        throw new HttpsError("permission-denied", "Anda tidak berwenang mereset password akun ini.");
    }

    try {
        // 1. Update password & revoke refresh tokens in Firebase Auth
        await admin.auth().updateUser(uid, {
            password: finalPassword,
        });
        await admin.auth().revokeRefreshTokens(uid);

        // 2. Terminate all active device sessions and clear FCM tokens
        const devicesSnap = await targetRef.collection("devices").get();
        const batch = db.batch();
        const now = admin.firestore.FieldValue.serverTimestamp();
        for (const doc of devicesSnap.docs) {
            batch.update(doc.ref, {
                isTerminated: true,
                fcmToken: null,
                terminatedBy: "Admin Password Reset",
                lastActiveAt: now,
            });
        }
        batch.update(targetRef, {
            fcmToken: null,
            activeSessionId: null,
            activeDeviceId: null,
            fcmTokenUpdatedAt: now,
        });
        await batch.commit();

        return {
            success: true,
            uid: uid,
            message: "Password berhasil di-reset.",
        };
    } catch (error: any) {
        console.error("Error resetting user password:", error);

        if (error instanceof HttpsError) {
            throw error;
        }
        if (error.code === "auth/user-not-found") {
            throw new HttpsError("not-found", "Akun tidak ditemukan di sistem Autentikasi.");
        }

        throw new HttpsError("internal", `Gagal mereset password: ${error.message}`);
    }
});
