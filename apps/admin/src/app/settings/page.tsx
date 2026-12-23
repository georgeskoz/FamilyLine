'use client';

import { useEffect, useState } from 'react';
import { doc, setDoc } from 'firebase/firestore';
import { getDb, getMinorAgeThreshold } from '@familyline/shared';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Input } from '@/components/ui/input';
import { useAdminAction } from '@/hooks/useAdminAction';

const MIN_AGE = 13;
const MAX_AGE = 21;

export default function SettingsPage() {
  const { busy, run } = useAdminAction();
  const [age, setAge] = useState<string | null>(null);

  useEffect(() => {
    void getMinorAgeThreshold().then((value) => setAge(String(value)));
  }, []);

  const save = (e: React.FormEvent) => {
    e.preventDefault();
    // Other saved values are left alone; only settings that work are shown here.
    void run({
      work: () =>
        setDoc(
          doc(getDb(), 'appConfig', 'global'),
          { minorAgeThreshold: Number(age) },
          { merge: true }
        ),
      success: 'Saved',
      failure: 'Your change was not saved. Please try again.',
      action: 'update_config',
      targetType: 'appConfig',
      targetId: 'global',
      details: `Set the age limit for children to ${age}`,
    });
  };

  return (
    <AdminGuard>
      <AdminShell title="Settings">
        <form onSubmit={save} className="max-w-xl rounded-xl border bg-white p-6 shadow-sm">
          <label htmlFor="child-age" className="block font-medium text-gray-900">
            Who counts as a child?
          </label>
          <p id="child-age-help" className="mt-1 text-sm text-gray-600">
            Anyone younger than this needs your approval before they can join a family. Choose
            between {MIN_AGE} and {MAX_AGE}.
          </p>
          <div className="mt-3 flex items-center gap-2">
            <Input
              id="child-age"
              aria-describedby="child-age-help"
              type="number"
              className="w-24"
              min={MIN_AGE}
              max={MAX_AGE}
              step={1}
              required
              disabled={age === null}
              value={age ?? ''}
              onChange={(e) => setAge(e.target.value)}
            />
            <span className="text-sm text-gray-600">years old</span>
          </div>
          <Button type="submit" className="mt-6" disabled={busy || age === null}>
            {busy ? 'Saving…' : 'Save'}
          </Button>
        </form>
      </AdminShell>
    </AdminGuard>
  );
}
