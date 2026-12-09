import { onDocumentDeleted } from "firebase-functions/v2/firestore";
import * as admin from "firebase-admin";

/**
 * Cloud Function to delete Firebase Auth account, /users metadata, and /devices
 * subcollection when a Guru or Santri document is deleted in Firestore.
 *
 * Security invariants:
 * - Verifies /users/{authUid} exists, its role matches the deleted collection ('guru' or 'santri'),
 *   and its linkedDocId strictly matches event.params.docId (prevents admin cascade-deleting super_admin/peer admin).
 * - Revokes refresh tokens and recursively deletes /users/{authUid}/devices/*.
 */
export const onDeleteUser = onDocumentDeleted(
    {
        document: "{collection}/{docId}",
        region: "us-central1",
    },
    async (event) => {
        const collection = event.params.collection;
        if (collection !== "guru" && collection !== "santri") {
            return;
        }

        const snap = event.data;
        if (!snap) {
            return;
        }

        const data = snap.data();
        const authUid = data?.authUid;

        if (typeof authUid !== "string" || !authUid.trim() || authUid.includes("/")) {
            console.log(`Document deleted in /${collection}/${event.params.docId} had no valid authUid.`);
            return;
        }

        const db = admin.firestore();
        const userRef = db.collection("users").doc(authUid);

        try {
            // Security check: verify target /users/{authUid} role & linkedDocId binding
            const userDoc = await userRef.get();
            if (!userDoc.exists) {
                console.log(`Skipping cascade delete: /users/${authUid} does not exist.`);
                return;
            }

            const userData = userDoc.data();
            if (userData?.role !== collection || userData?.linkedDocId !== event.params.docId) {
                console.warn(
                    `Refusing cascade delete for UID ${authUid}: role=${userData?.role}, linkedDocId=${userData?.linkedDocId}, expected ${collection}/${event.params.docId}`
                );
                return;
            }

            // 1. Revoke tokens and delete Firebase Auth user
            try {
                await admin.auth().revokeRefreshTokens(authUid);
                await admin.auth().deleteUser(authUid);
            } catch (authErr: any) {
                if (authErr.code !== "auth/user-not-found") {
                    throw authErr;
                }
            }

            // 2. Delete /users/{authUid}/devices/* subcollection and /users/{authUid}
            const devicesSnap = await userRef.collection("devices").get();
            const batch = db.batch();
            for (const devDoc of devicesSnap.docs) {
                batch.delete(devDoc.ref);
            }
            batch.delete(userRef);
            await batch.commit();

            console.log(`Successfully cascade-deleted Auth, metadata, and devices for UID: ${authUid}`);
        } catch (error: any) {
            console.error(`Error attempting to delete user ${authUid}:`, error);
        }
    }
);
