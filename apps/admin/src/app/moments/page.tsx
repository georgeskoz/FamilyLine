'use client';

import { useEffect, useMemo, useState } from 'react';
import {
  collection,
  onSnapshot,
  doc,
  updateDoc,
  orderBy,
  query,
} from 'firebase/firestore';
import { getDb, Moment, FamilyGroup } from '@familyline/shared';
import { Flag, Heart, Image, Video } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { logAdminAction } from '@/lib/adminLog';
import { useAdminUser } from '@/hooks/useAdminUser';
import { usePagination } from '@/hooks/usePagination';
import { useToast } from '@/components/providers/ToastProvider';
import { EmptyState } from '@/components/admin/EmptyState';
import { Pagination } from '@/components/admin/Pagination';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { normalizeMoment, normalizeGroup, formatDate, displayField } from '@/lib/normalize';

type MediaFilter = 'all' | 'photo' | 'video' | 'voice';

export default function MomentsPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [moments, setMoments] = useState<Moment[]>([]);
  const [groups, setGroups] = useState<FamilyGroup[]>([]);
  const [groupFilter, setGroupFilter] = useState('all');
  const [typeFilter, setTypeFilter] = useState<MediaFilter>('all');
  const [dateFrom, setDateFrom] = useState('');
  const [dateTo, setDateTo] = useState('');
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const unsubs = [
      onSnapshot(query(collection(getDb(), 'moments'), orderBy('createdAt', 'desc')), (snap) => {
        setMoments(
          snap.docs.map((d) => normalizeMoment(d.id, d.data() as Record<string, unknown>))
        );
        setLoading(false);
      }, () => {
        onSnapshot(collection(getDb(), 'moments'), (snap) => {
          setMoments(
            snap.docs.map((d) => normalizeMoment(d.id, d.data() as Record<string, unknown>))
          );
          setLoading(false);
        });
      }),
      onSnapshot(collection(getDb(), 'familyGroups'), (snap) => {
        setGroups(snap.docs.map((d) => normalizeGroup(d.id, d.data() as Record<string, unknown>)));
      }),
    ];
    return () => unsubs.forEach((u) => u());
  }, []);

  const groupsMap = useMemo(() => {
    const map = new Map<string, string>();
    groups.forEach((g) => map.set(g.id, g.name));
    return map;
  }, [groups]);

  const filtered = useMemo(() => {
    const fromTs = dateFrom ? new Date(dateFrom).getTime() : 0;
    const toTs = dateTo ? new Date(dateTo).getTime() + 86400000 : Infinity;

    return moments.filter((m) => {
      const matchesGroup = groupFilter === 'all' || m.groupId === groupFilter;
      const matchesType = typeFilter === 'all' || m.type === typeFilter;
      const matchesDate = m.createdAt >= fromTs && m.createdAt <= toTs;
      return matchesGroup && matchesType && matchesDate;
    });
  }, [moments, groupFilter, typeFilter, dateFrom, dateTo]);

  const { page, setPage, totalPages, paginatedItems, resetPage, pageSize, totalItems } =
    usePagination(filtered, 12);

  useEffect(() => {
    resetPage();
  }, [groupFilter, typeFilter, dateFrom, dateTo, resetPage]);

  const handleFlag = async (moment: Moment) => {
    try {
      await updateDoc(doc(getDb(), 'moments', moment.id), {
        flagged: true,
        moderationStatus: 'pending',
        flagReason: 'Flagged by admin for review',
      });
      await logAdminAction(
        adminUid,
        adminName,
        'flag_moment',
        moment.id,
        'moment',
        `Flagged moment by ${moment.senderName} for moderation`
      );
      toast('Sent to moderation queue');
    } catch {
      toast('Failed to flag moment', 'error');
    }
  };

  return (
    <AdminGuard>
      <AdminShell title="Family Moments">
        <div className="mb-6 flex flex-col gap-4 lg:flex-row lg:items-end">
          <div>
            <label className="mb-1 block text-sm font-medium">Group</label>
            <select
              value={groupFilter}
              onChange={(e) => setGroupFilter(e.target.value)}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            >
              <option value="all">All groups</option>
              {groups.map((g) => (
                <option key={g.id} value={g.id}>
                  {g.name}
                </option>
              ))}
            </select>
          </div>
          <div>
            <label className="mb-1 block text-sm font-medium">Media type</label>
            <select
              value={typeFilter}
              onChange={(e) => setTypeFilter(e.target.value as MediaFilter)}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            >
              <option value="all">All types</option>
              <option value="photo">Photos</option>
              <option value="video">Videos</option>
              <option value="voice">Voice</option>
            </select>
          </div>
          <div>
            <label className="mb-1 block text-sm font-medium">From</label>
            <input
              type="date"
              value={dateFrom}
              onChange={(e) => setDateFrom(e.target.value)}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            />
          </div>
          <div>
            <label className="mb-1 block text-sm font-medium">To</label>
            <input
              type="date"
              value={dateTo}
              onChange={(e) => setDateTo(e.target.value)}
              className="h-10 rounded-md border border-input bg-background px-3 text-sm"
            />
          </div>
        </div>

        {loading ? (
          <CardSkeletonGrid count={6} />
        ) : filtered.length === 0 ? (
          <EmptyState title="No moments found" description="Try adjusting your filters." icon={Heart} />
        ) : (
          <>
            <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3 xl:grid-cols-4">
              {paginatedItems.map((moment) => (
                <div key={moment.id} className="overflow-hidden rounded-xl border bg-white shadow-sm">
                  <div className="flex aspect-square items-center justify-center bg-gray-100">
                    {moment.type === 'video' ? (
                      <Video className="h-12 w-12 text-gray-400" />
                    ) : moment.type === 'voice' ? (
                      <Heart className="h-12 w-12 text-gray-400" />
                    ) : moment.thumbnailUrl || moment.url ? (
                      // eslint-disable-next-line @next/next/no-img-element
                      <img
                        src={moment.thumbnailUrl || moment.url}
                        alt=""
                        className="h-full w-full object-cover"
                      />
                    ) : (
                      <Image className="h-12 w-12 text-gray-400" />
                    )}
                  </div>
                  <div className="space-y-1 p-3">
                    <div className="flex items-center justify-between">
                      <p className="truncate text-sm font-medium">{moment.senderName}</p>
                      <Badge variant="secondary">{moment.type}</Badge>
                    </div>
                    <p className="truncate text-xs text-gray-500">
                      {displayField(groupsMap.get(moment.groupId), 'Unknown')}
                    </p>
                    <p className="text-xs text-gray-400">{formatDate(moment.createdAt)}</p>
                    <Button
                      variant="outline"
                      size="sm"
                      className="mt-2 w-full"
                      disabled={moment.flagged}
                      onClick={() => handleFlag(moment)}
                    >
                      <Flag className="mr-1 h-4 w-4" />
                      {moment.flagged ? 'Flagged' : 'Flag'}
                    </Button>
                  </div>
                </div>
              ))}
            </div>
            <div className="mt-4 overflow-hidden rounded-xl border bg-white shadow-sm">
              <Pagination
                page={page}
                totalPages={totalPages}
                totalItems={totalItems}
                pageSize={pageSize}
                onPageChange={setPage}
              />
            </div>
          </>
        )}
      </AdminShell>
    </AdminGuard>
  );
}
