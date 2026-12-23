'use client';

import { useState } from 'react';
import { useToast } from '@/components/providers/ToastProvider';
import { logAdminAction } from '@/lib/adminLog';
import { friendlyError } from '@/lib/friendlyError';
import { useAdminUser } from './useAdminUser';

interface AdminAction {
  /** Does the work. The id it returns, if any, replaces `targetId` in the history. */
  work: (adminUid: string) => Promise<string | void>;
  success: string;
  failure: string;
  /** What the history page will say. */
  action: string;
  targetType: string;
  targetId: string;
  details: string;
  notes?: string;
}

/** Runs one admin action, records it in the history and tells the admin how it went. */
export function useAdminAction() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [busy, setBusy] = useState(false);

  const run = async (a: AdminAction): Promise<boolean> => {
    setBusy(true);
    try {
      const id = (await a.work(adminUid)) || a.targetId;
      // The action itself worked, so a history problem must not look like a failure.
      await logAdminAction(
        adminUid,
        adminName,
        a.action,
        id,
        a.targetType,
        a.details,
        a.notes
      ).catch((err) => console.error('[admin] could not write history:', err));
      toast(a.success);
      return true;
    } catch (err) {
      console.error(`[admin] ${a.action} failed:`, err);
      toast(friendlyError(err, a.failure), 'error');
      return false;
    } finally {
      setBusy(false);
    }
  };

  return { busy, run };
}
