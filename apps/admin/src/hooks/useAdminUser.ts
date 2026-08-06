'use client';

import { useEffect, useState } from 'react';
import { onAuthStateChanged } from 'firebase/auth';
import { getAuthInstance } from '@familyline/shared';

export function useAdminUser() {
  const [adminUid, setAdminUid] = useState('');
  const [adminName, setAdminName] = useState('Admin');

  useEffect(() => {
    return onAuthStateChanged(getAuthInstance(), (user) => {
      if (user) {
        setAdminUid(user.uid);
        setAdminName(user.displayName ?? 'Admin');
      }
    });
  }, []);

  return { adminUid, adminName };
}
