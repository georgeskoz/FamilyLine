'use client';

import { useSafetyActions } from '@/components/Safety';

/** `people` is `users.blockedPeople`: uid to the name they had. */
export function BlockedPeople({ people }: { people: Record<string, string> }) {
  const { unblock } = useSafetyActions();
  const blocked = Object.entries(people).sort(([, a], [, b]) => a.localeCompare(b));

  return (
    <div className="min-w-0 flex-1">
      <p className="font-semibold text-navy">People you’ve blocked</p>
      {blocked.length === 0 ? (
        <p className="text-sm text-navy/70">
          Nobody. To block someone, open your chat with them and choose the three dots.
        </p>
      ) : (
        <ul>
          {blocked.map(([uid, name]) => (
            <li key={uid} className="flex items-center justify-between gap-3">
              <span className="truncate text-navy">{name}</span>
              <button
                type="button"
                className="min-h-touch px-2 font-semibold text-brand"
                aria-label={`Unblock ${name}`}
                onClick={() => void unblock(uid, name)}
              >
                Unblock
              </button>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
