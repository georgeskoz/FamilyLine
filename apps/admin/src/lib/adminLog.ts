'use client';

import { collection, addDoc } from 'firebase/firestore';
import { getDb } from '@familyline/shared';

export async function logAdminAction(
  adminUid: string,
  adminName: string,
  action: string,
  targetId: string,
  targetType: string,
  details: string,
  notes?: string
) {
  await addDoc(collection(getDb(), 'adminLogs'), {
    action,
    adminUid,
    adminName,
    targetId,
    targetType,
    details,
    notes: notes ?? '',
    timestamp: Date.now(),
  });
}
