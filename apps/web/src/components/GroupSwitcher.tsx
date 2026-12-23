'use client';

import { useState } from 'react';
import { ChevronDown, LogIn, Plus, Users } from 'lucide-react';
import { FamilyGroup, GROUP_ROLE_LABELS } from '@familyline/shared';

interface GroupSwitcherProps {
  groups: FamilyGroup[];
  activeGroupId: string;
  currentUid: string;
  onGroupChange: (groupId: string) => void;
  onCreateGroup: () => void;
  onJoinGroup: () => void;
}

export function GroupSwitcher({
  groups,
  activeGroupId,
  currentUid,
  onGroupChange,
  onCreateGroup,
  onJoinGroup,
}: GroupSwitcherProps) {
  const [open, setOpen] = useState(false);
  const activeGroup = groups.find((g) => g.id === activeGroupId);
  const isActiveAdmin = activeGroup?.adminUid === currentUid;

  if (groups.length === 0) return null;

  return (
    <div className="relative">
      <button
        type="button"
        onClick={() => setOpen(!open)}
        className="flex w-full min-h-touch items-center justify-between rounded-xl border-2 border-navy/15 bg-white px-4 py-3 text-left transition-colors hover:border-navy/30"
      >
        <div className="flex items-center gap-3">
          <div className="flex h-10 w-10 items-center justify-center rounded-full bg-navy/10">
            <Users className="h-5 w-5 text-navy" />
          </div>
          <div>
            <p className="text-xs font-medium text-navy/50">Your family</p>
            <p className="text-base font-semibold text-navy">
              {activeGroup?.name ?? 'Choose a family'}
            </p>
            {isActiveAdmin && activeGroup && (
              <p className="text-xs font-medium text-accent">You’re the admin</p>
            )}
          </div>
        </div>
        <ChevronDown
          className={`h-5 w-5 text-navy/50 transition-transform ${open ? 'rotate-180' : ''}`}
        />
      </button>

      {open && (
        <div className="absolute left-0 right-0 top-full z-50 mt-2 overflow-hidden rounded-xl border border-navy/10 bg-white shadow-lg">
          {groups.map((group) => {
            const isAdmin = group.adminUid === currentUid;
            const peopleCount = group.memberUids.length;
            return (
              <button
                key={group.id}
                type="button"
                onClick={() => {
                  onGroupChange(group.id);
                  setOpen(false);
                }}
                className={`flex w-full min-h-touch flex-col gap-1 px-4 py-3 text-left transition-colors hover:bg-warm-cream ${
                  group.id === activeGroupId ? 'bg-warm-cream' : ''
                }`}
              >
                <div className="flex items-center justify-between gap-2">
                  <span
                    className={`text-base ${group.id === activeGroupId ? 'font-semibold text-navy' : 'text-navy'}`}
                  >
                    {group.name}
                  </span>
                  {isAdmin && (
                    <span className="rounded-full bg-navy/10 px-2 py-0.5 text-xs font-semibold text-navy">
                      {GROUP_ROLE_LABELS.admin}
                    </span>
                  )}
                </div>
                <span className="text-xs text-navy/50">
                  {peopleCount} {peopleCount === 1 ? 'person' : 'people'}
                </span>
              </button>
            );
          })}
          <button
            type="button"
            onClick={() => {
              setOpen(false);
              onCreateGroup();
            }}
            className="flex w-full min-h-touch items-center gap-2 border-t border-navy/10 px-4 py-3 text-left font-medium text-accent transition-colors hover:bg-warm-cream"
          >
            <Plus className="h-5 w-5" />
            Start a new family
          </button>
          <button
            type="button"
            onClick={() => {
              setOpen(false);
              onJoinGroup();
            }}
            className="flex w-full min-h-touch items-center gap-2 border-t border-navy/10 px-4 py-3 text-left font-medium text-navy transition-colors hover:bg-warm-cream"
          >
            <LogIn className="h-5 w-5" />
            Join a family with a code
          </button>
        </div>
      )}
    </div>
  );
}
