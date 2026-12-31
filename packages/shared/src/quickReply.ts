import { get, ref, set } from 'firebase/database';
import { collection, doc, getDoc, increment, setDoc, writeBatch } from 'firebase/firestore';
import { conversationIdFor } from './constants';
import { linkablePhoto } from './profilePhoto';
import { getDb, getRtdb } from './firebaseConfig';

/**
 * What someone who can't talk sends with one tap, for a call or the doorbell.
 * `coming`: will join or call in a moment. `later`: not available now.
 */
export type QuickReply = 'coming' | 'later';

/** Saved in Messages. The app translates these exact words. */
export const QUICK_REPLY_MESSAGES: Record<QuickReply, string> = {
  coming: 'I can’t right now, but I’ll join you or call you in a moment.',
  later: 'I’m not available now. I’ll get back to you later.',
};

/** What the person who called or rang reads. */
export const quickReplyFrom = (name: string, reply: QuickReply) =>
  reply === 'coming'
    ? `${name} is coming and will join or call you in a moment`
    : `${name} isn’t available now and will get back to you later`;

const replyRef = (callId: string) => ref(getRtdb(), `calls/${callId}/reply`);

const within = <T>(ms: number, work: Promise<T>) =>
  Promise.race([
    work,
    new Promise<never>((_, reject) => setTimeout(() => reject(new Error('Too slow')), ms)),
  ]);

/** Leaves a reply for the caller. Do this before the call ends. */
export async function saveCallReply(callId: string, reply: QuickReply): Promise<void> {
  try {
    await within(3000, set(replyRef(callId), reply));
  } catch (err) {
    console.error('[call] could not save the reply:', err);
  }
}

/** The reply of someone who declined, if they sent one. */
export async function readCallReply(callId: string): Promise<QuickReply | null> {
  try {
    const value = (await within(3000, get(replyRef(callId)))).val();
    return value === 'coming' || value === 'later' ? value : null;
  } catch {
    return null;
  }
}

/** Sends the reply in the private chat of two people who share a family. */
export async function sendQuickReply({
  me,
  to,
  groupId,
  reply,
}: {
  me: { uid: string; name: string; photo: string };
  to: { uid: string; name: string };
  groupId: string;
  reply: QuickReply;
}): Promise<void> {
  if (!groupId) return;
  const text = QUICK_REPLY_MESSAGES[reply];
  const now = Date.now();
  const chat = doc(getDb(), 'conversations', conversationIdFor(me.uid, to.uid));

  // The security rules only accept a message once its chat exists.
  if (!(await getDoc(chat)).exists()) {
    await setDoc(chat, {
      participantUids: [me.uid, to.uid].sort(),
      groupId,
      participantNames: { [me.uid]: me.name, [to.uid]: to.name },
      participantPhotos: { [me.uid]: linkablePhoto(me.photo), [to.uid]: '' },
      lastMessageText: '',
      lastSenderUid: me.uid,
      lastMessageAt: 0,
      unreadCounts: { [me.uid]: 0, [to.uid]: 0 },
      archivedBy: { [me.uid]: false, [to.uid]: false },
      createdAt: now,
    });
  }

  const batch = writeBatch(getDb());
  batch.set(doc(collection(chat, 'messages')), {
    senderUid: me.uid,
    recipientUid: to.uid,
    type: 'text',
    text,
    createdAt: now,
    read: false,
    reactions: {},
    readBy: [],
  });
  batch.set(
    chat,
    {
      lastMessageText: text,
      lastSenderUid: me.uid,
      lastMessageAt: now,
      unreadCounts: { [to.uid]: increment(1), [me.uid]: 0 },
      archivedBy: { [me.uid]: false },
    },
    { merge: true }
  );
  await batch.commit();
}
