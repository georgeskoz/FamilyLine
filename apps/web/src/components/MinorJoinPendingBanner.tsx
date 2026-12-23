'use client';

import { Baby, Clock } from 'lucide-react';
import { MinorJoinRequest } from '@familyline/shared';

interface MinorJoinPendingBannerProps {
  pending: MinorJoinRequest[];
}

export function MinorJoinPendingBanner({ pending }: MinorJoinPendingBannerProps) {
  if (pending.length === 0) return null;

  return (
    <div className="card mb-6 border-amber-200 bg-amber-50">
      <div className="flex items-start gap-3">
        <Baby className="mt-0.5 h-5 w-5 shrink-0 text-amber-700" />
        <div>
          <p className="font-semibold text-navy">Almost there</p>
          <ul className="mt-2 space-y-2 text-sm text-navy/70">
            {pending.map((request) => (
              <li key={request.id} className="flex items-center gap-2">
                <Clock className="h-4 w-4 text-amber-600" />
                Waiting to join{' '}
                <span className="font-medium text-navy">{request.groupName ?? 'your family'}</span>
              </li>
            ))}
          </ul>
          <p className="mt-3 text-xs text-navy/50">
            Because you’re under 18, a FamilyLine admin checks this first. You don’t need to do
            anything else.
          </p>
        </div>
      </div>
    </div>
  );
}
