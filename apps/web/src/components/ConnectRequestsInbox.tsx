'use client';

import { useState } from 'react';
import { Check, X } from 'lucide-react';
import { ConnectRequest, respondToConnectRequest } from '@familyline/shared';
import { friendlyError } from '@/lib/friendlyError';

interface ConnectRequestsInboxProps {
  requests: ConnectRequest[];
  reviewerUid: string;
  onResponded: () => void;
}

export function ConnectRequestsInbox({
  requests,
  reviewerUid,
  onResponded,
}: ConnectRequestsInboxProps) {
  const [loadingId, setLoadingId] = useState<string | null>(null);
  const [error, setError] = useState('');

  if (requests.length === 0) return null;

  const handleAction = async (request: ConnectRequest, action: 'accepted' | 'rejected') => {
    setLoadingId(request.id);
    setError('');
    try {
      await respondToConnectRequest(request, action, reviewerUid);
      onResponded();
    } catch (err) {
      setError(friendlyError(err, 'We couldn’t save your answer. Please try again.'));
    } finally {
      setLoadingId(null);
    }
  };

  return (
    <section className="card mb-6 space-y-3">
      <h2 className="text-lg font-semibold text-navy">A family wants to link with yours</h2>
      <p className="text-sm text-navy/60">
        If you say yes, both families can see and call each other.
      </p>
      {error && (
        <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{error}</div>
      )}
      <div className="space-y-3">
        {requests.map((request) => (
          <div key={request.id} className="rounded-xl border border-navy/10 p-4">
            <p className="font-medium text-navy">{request.fromGroupName}</p>
            <p className="mt-1 text-sm text-navy/50">
              Asked by {request.requestedByName || 'their family admin'}
            </p>
            <div className="mt-3 flex gap-2">
              <button
                type="button"
                disabled={loadingId === request.id}
                onClick={() => handleAction(request, 'accepted')}
                className="btn-primary flex flex-1 items-center justify-center gap-2 py-2"
              >
                <Check className="h-4 w-4" />
                Yes, link us
              </button>
              <button
                type="button"
                disabled={loadingId === request.id}
                onClick={() => handleAction(request, 'rejected')}
                className="btn-secondary flex flex-1 items-center justify-center gap-2 py-2 text-red-600"
              >
                <X className="h-4 w-4" />
                No thanks
              </button>
            </div>
          </div>
        ))}
      </div>
    </section>
  );
}
