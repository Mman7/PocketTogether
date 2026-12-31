import { getApps, getApp, initializeApp } from 'firebase-admin/app';
import { FieldValue, Firestore } from 'firebase-admin/firestore';
import { BatchResponse, getMessaging } from 'firebase-admin/messaging';

import { RoomNotification } from './notification.types';

const app = getApps().length === 0 ? initializeApp() : getApp();
const messaging = getMessaging(app);

export async function notifyRoomMembers(
  db: Firestore,
  roomId: string,
  actorUserId: string,
  eventId: string,
  notification: RoomNotification,
): Promise<void> {
  const eventRef = db
    .collection('rooms')
    .doc(roomId)
    .collection('notificationEvents')
    .doc(eventId);
  const shouldSend = await db.runTransaction(async (transaction) => {
    const event = await transaction.get(eventRef);
    if (event.exists && event.get('status') === 'sent') return false;
    if (event.exists) {
      transaction.update(eventRef, { updatedAt: FieldValue.serverTimestamp() });
    } else {
      transaction.create(eventRef, {
        status: 'pending',
        createdAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
    }
    return true;
  });
  if (!shouldSend) return;

  const room = await db.collection('rooms').doc(roomId).get();
  const memberIds = room.get('memberIds');
  if (!Array.isArray(memberIds)) return;

  const registrationDocuments = (
    await Promise.all(
      memberIds
        .filter((memberId): memberId is string =>
          typeof memberId === 'string' && memberId !== actorUserId,
        )
        .map(async (memberId) =>
          db.collection('users').doc(memberId).collection('fcmTokens').get(),
        ),
    )
  ).flatMap((snapshot) => snapshot.docs);

  for (let offset = 0; offset < registrationDocuments.length; offset += 500) {
    const batch = registrationDocuments.slice(offset, offset + 500);
    for (const field of ['fid', 'token'] as const) {
      const targets = batch.flatMap((document) => {
        const value = document.get(field);
        return typeof value === 'string' && value.length > 0
          ? [{ document, value }]
          : [];
      });
      if (targets.length === 0) continue;

      const message = {
        notification: { title: notification.title, body: notification.body },
        data: notification.data,
      };
      const result: BatchResponse =
        field === 'fid'
          ? await messaging.sendEachForMulticast({
              ...message,
              fids: targets.map(({ value }) => value),
            })
          : await messaging.sendEachForMulticast({
              ...message,
              tokens: targets.map(({ value }) => value),
            });

      await Promise.all(
        result.responses.map((response, index) => {
          if (response.success) return Promise.resolve();
          const code = response.error?.code;
          if (
            code !== 'messaging/registration-token-not-registered' &&
            code !== 'messaging/invalid-registration-token'
          ) {
            console.error('FCM delivery failed', { code });
            return Promise.resolve();
          }
          return targets[index].document.ref.delete();
        }),
      );
    }
  }

  await eventRef.update({ status: 'sent', updatedAt: FieldValue.serverTimestamp() });
}
