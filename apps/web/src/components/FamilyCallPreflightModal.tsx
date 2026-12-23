'use client';

import { useMemo, useState } from 'react';
import {
  FamilyMember,
  CallType,
  MAX_FAMILY_CALL_QUEUE_SIZE,
  RELATIONSHIP_LABELS,
  listFamilyCallCandidates,
} from '@familyline/shared';
import { Phone, Video, X, Users } from 'lucide-react';
import { Avatar } from '@/components/Avatar';

interface FamilyCallPreflightModalProps {
  open: boolean;
  members: FamilyMember[];
  groupAdminUid: string;
  currentUid: string;
  onClose: () => void;
  onStart: (callType: CallType) => void;
}

export function FamilyCallPreflightModal({
  open,
  members,
  groupAdminUid,
  currentUid,
  onClose,
  onStart,
}: FamilyCallPreflightModalProps) {
  const [callType, setCallType] = useState<CallType>('voice');

  const candidates = useMemo(
    () => listFamilyCallCandidates(members, groupAdminUid, currentUid),
    [members, groupAdminUid, currentUid]
  );
  const queue = candidates.slice(0, MAX_FAMILY_CALL_QUEUE_SIZE);
  const overLimit = candidates.length > MAX_FAMILY_CALL_QUEUE_SIZE;

  if (!open) return null;

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div
        className="flex max-h-[90vh] w-full max-w-md flex-col rounded-2xl bg-white shadow-xl"
        role="dialog"
        aria-modal="true"
        aria-labelledby="family-call-preflight-title"
      >
        <div className="flex items-start justify-between gap-3 border-b border-navy/10 px-6 py-4">
          <div>
            <h2 id="family-call-preflight-title" className="text-lg font-semibold text-navy">
              Call Entire Family
            </h2>
            <p className="text-sm text-navy/60">
              Members are called one by one in this order.
            </p>
          </div>
          <button
            type="button"
            onClick={onClose}
            className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/50 hover:bg-warm-cream"
            aria-label="Close"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="space-y-4 overflow-y-auto px-6 py-4">
          <div>
            <p className="mb-2 text-sm font-medium text-navy/70">Call type</p>
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => setCallType('voice')}
                className={`flex min-h-touch items-center justify-center gap-2 rounded-xl border-2 px-3 py-3 font-medium transition-colors ${
                  callType === 'voice'
                    ? 'border-navy bg-navy text-white'
                    : 'border-navy/15 text-navy hover:bg-warm-cream'
                }`}
              >
                <Phone className="h-5 w-5" />
                Voice
              </button>
              <button
                type="button"
                onClick={() => setCallType('video')}
                className={`flex min-h-touch items-center justify-center gap-2 rounded-xl border-2 px-3 py-3 font-medium transition-colors ${
                  callType === 'video'
                    ? 'border-accent bg-accent text-white'
                    : 'border-navy/15 text-navy hover:bg-warm-cream'
                }`}
              >
                <Video className="h-5 w-5" />
                Video
              </button>
            </div>
          </div>

          <div className="flex items-center gap-2 rounded-xl bg-warm-cream px-4 py-3 text-sm text-navy">
            <Users className="h-5 w-5 shrink-0 text-navy/60" />
            <span>
              Will call <strong>{queue.length}</strong>{' '}
              {queue.length === 1 ? 'member' : 'members'}
            </span>
          </div>

          {overLimit && (
            <div className="rounded-xl bg-amber-50 px-4 py-3 text-sm text-amber-900">
              Only the first {MAX_FAMILY_CALL_QUEUE_SIZE} members will be called (
              {candidates.length} in group).
            </div>
          )}

          {queue.length === 0 ? (
            <p className="text-sm text-navy/50">No other family members to call yet.</p>
          ) : (
            <ol className="space-y-2">
              {queue.map((member, index) => (
                <li
                  key={member.uid}
                  className="flex items-center gap-3 rounded-xl border border-navy/10 px-3 py-2"
                >
                  <span className="w-6 text-center text-sm font-semibold text-navy/40">
                    {index + 1}
                  </span>
                  <Avatar name={member.displayName} photoURL={member.photoURL} size="sm" />
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-medium text-navy">{member.displayName}</p>
                    <p className="truncate text-xs text-navy/50">
                      {member.relationshipPending
                        ? 'Pending relationship'
                        : RELATIONSHIP_LABELS[member.relationship]}
                    </p>
                  </div>
                </li>
              ))}
            </ol>
          )}
        </div>

        <div className="flex gap-3 border-t border-navy/10 px-6 py-4">
          <button type="button" onClick={onClose} className="btn-secondary flex-1">
            Cancel
          </button>
          <button
            type="button"
            onClick={() => onStart(callType)}
            disabled={queue.length === 0}
            className="btn-primary flex-1"
          >
            Start Family Call
          </button>
        </div>
      </div>
    </div>
  );
}
