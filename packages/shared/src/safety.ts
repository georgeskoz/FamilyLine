import {
  arrayUnion,
  collection,
  deleteField,
  doc,
  FieldPath,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';
import { getDb } from './firebaseConfig';
import { Report } from './types';

export const REPORT_REASON_LABELS: Record<Report['reason'], string> = {
  bullying: 'Bullying or hate',
  sexual: 'Nudity or sexual content',
  violence: 'Violence or threats',
  child: 'A child may be at risk',
  other: 'Something else',
};

/** What someone is reporting, with enough for an admin to judge it. */
export type ReportTarget = Pick<
  Report,
  'targetType' | 'targetId' | 'reportedUid' | 'reportedName' | 'groupId'
> &
  Partial<Pick<Report, 'text' | 'mediaUrl' | 'mediaType'>>;

/**
 * Stops `otherUid` calling and messaging `uid`. The security rules and the
 * server that rings phones read the same list.
 */
export const blockPerson = (uid: string, otherUid: string, name: string) =>
  updateDoc(doc(getDb(), 'users', uid), new FieldPath('blockedPeople', otherUid), name);

export const unblockPerson = (uid: string, otherUid: string) =>
  updateDoc(doc(getDb(), 'users', uid), new FieldPath('blockedPeople', otherUid), deleteField());

/** Sends a report to the admin panel and hides the content from the reporter. */
export async function sendReport(
  reporterUid: string,
  target: ReportTarget,
  reason: Report['reason'],
  note = ''
): Promise<void> {
  const db = getDb();
  const batch = writeBatch(db);
  batch.set(doc(collection(db, 'reports')), {
    reporterUid,
    reason,
    note: note.trim().slice(0, 500),
    status: 'open',
    createdAt: Date.now(),
    targetType: target.targetType,
    targetId: target.targetId,
    reportedUid: target.reportedUid,
    reportedName: target.reportedName,
    groupId: target.groupId,
    // Private chats are closed to admins, so a reported message is copied here.
    text: (target.text ?? '').slice(0, 2000),
    mediaUrl: target.mediaUrl ?? '',
    mediaType: target.mediaType ?? '',
  });
  if (target.targetType !== 'person') {
    batch.update(doc(db, 'users', reporterUid), { hiddenContent: arrayUnion(target.targetId) });
  }
  await batch.commit();
}
