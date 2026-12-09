import * as admin from "firebase-admin";

const FCM_BATCH_LIMIT = 500;
export const MAX_DEVICES_PER_USER = 10;

/**
 * Validates that a Firestore document ID is a non-empty single path segment.
 */
export function isValidDocId(id: unknown): id is string {
    return typeof id === "string" && id.trim().length > 0 && !id.includes("/");
}

/**
 * Dispatches FCM TokenMessages in chunks of at most 500 (Firebase Admin SDK hard limit),
 * preventing single-user >500 device fan-out from aborting the entire batch.
 */
export async function sendEachChunked(
    messaging: admin.messaging.Messaging,
    messages: admin.messaging.TokenMessage[]
): Promise<{
    successCount: number;
    failureCount: number;
    responses: admin.messaging.SendResponse[];
}> {
    let successCount = 0;
    let failureCount = 0;
    const responses: admin.messaging.SendResponse[] = [];

    for (let i = 0; i < messages.length; i += FCM_BATCH_LIMIT) {
        const chunk = messages.slice(i, i + FCM_BATCH_LIMIT);
        const res = await messaging.sendEach(chunk);
        successCount += res.successCount;
        failureCount += res.failureCount;
        responses.push(...res.responses);
    }

    return { successCount, failureCount, responses };
}
