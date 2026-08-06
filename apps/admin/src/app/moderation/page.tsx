'use client';

import { useEffect, useMemo, useState } from 'react';
import {
  collection,
  onSnapshot,
  doc,
  updateDoc,
  deleteDoc,
  query,
  where,
  orderBy,
} from 'firebase/firestore';
import { ref, deleteObject } from 'firebase/storage';
import { getDb, getStorageInstance, Moment } from '@familyline/shared';
import { ShieldAlert, Check, Trash2, Image, Video } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Button } from '@/components/ui/button';
import { Badge } from '@/components/ui/badge';
import { logAdminAction } from '@/lib/adminLog';
import { useAdminUser } from '@/hooks/useAdminUser';
import { useToast } from '@/components/providers/ToastProvider';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { EmptyState } from '@/components/admin/EmptyState';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { normalizeMoment, normalizeGroup, formatDate, displayField } from '@/lib/normalize';

type MediaFilter = 'all' | 'photo' | 'video';

export default function ModerationPage() {
  const { adminUid, adminName } = useAdminUser();
  const { toast } = useToast();
  const [moments, setMoments] = useState<Moment[]>([]);
  const [groupsMap, setGroupsMap] = useState<Map<string, string>>(new Map());
  const [mediaFilter, setMediaFilter] = useState<MediaFilter>('all');
  const [loading, setLoading] = useState(true);
  const [removeTarget, setRemoveTarget] = useState<Moment | null>(null);
  const [actionLoading, setActionLoading] = useState(false);

  useEffect(() => {
    const unsubs = [
      onSnapshot(
        query(collection(getDb(), 'moments'), where('flagged', '==', true), orderBy('createdAt', 'desc')),
        (snap) => {
          setMoments(
            snap.docs.map((d) => normalizeMoment(d.id, d.data() as Record<string, unknown>))
          );
          setLoading(false);
        },
        () => {
          onSnapshot(
            query(collection(getDb(), 'moments'), where('flagged', '==', true)),
            (snap) => {
              setMoments(
                snap.docs.map((d) => normalizeMoment(d.id, d.data() as Record<string, unknown>))
              );
              setLoading(false);
            }
          );
        }
      ),
      onSnapshot(collection(getDb(), 'familyGroups'), (snap) => {
        const map = new Map<string, string>();
        snap.docs.forEach((d) => {
          const g = normalizeGroup(d.id, d.data() as Record<string, unknown>);
          map.set(g.id, g.name);
        });
        setGroupsMap(map);
      }),
    ];
    return () => unsubs.forEach((u) => u());
  }, []);

  const filtered = useMemo(() => {
    if (mediaFilter === 'all') return moments;
    return moments.filter((m) => m.type === mediaFilter);
  }, [moments, mediaFilter]);

  const handleApprove = async (moment: Moment) => {
    try {
      await updateDoc(doc(getDb(), 'moments', moment.id), {
        flagged: false,
        moderationStatus: 'approved',
      });
      await logAdminAction(
        adminUid,
        adminName,
        'approve_moment',
        moment.id,
        'moment',
        `Approved moment by ${moment.senderName}`
      );
      toast('Content approved');
    } catch {
      toast('Failed to approve content', 'error');
    }
  };

  const handleRemove = async (moment: Moment) => {
    setActionLoading(true);
    try {
      if (moment.url) {
        try {
          const storageRef = ref(getStorageInstance(), moment.url);
          await deleteObject(storageRef);
        } catch {
          // URL may be full download URL rather than path — continue with Firestore delete
        }
      }
      await deleteDoc(doc(getDb(), 'moments', moment.id));
      await logAdminAction(
        adminUid,
        adminName,
        'remove_moment',
        moment.id,
        'moment',
        `Removed flagged moment by ${moment.senderName}`
      );
      toast('Content removed');
    } catch {
      toast('Failed to remove content', 'error');
    } finally {
      setActionLoading(false);
      setRemoveTarget(null);
    }
  };

  return (
    <AdminGuard>
      <AdminShell title="Moderation">
        <div className="mb-6 flex gap-2">
          {(['all', 'photo', 'video'] as MediaFilter[]).map((f) => (
            <Button
              key={f}
              variant={mediaFilter === f ? 'default' : 'outline'}
              size="sm"
              onClick={() => setMediaFilter(f)}
            >
              {f === 'all' ? 'All' : f === 'photo' ? 'Photos' : 'Videos'}
            </Button>
          ))}
        </div>

        {loading ? (
          <CardSkeletonGrid count={6} />
        ) : filtered.length === 0 ? (
          <EmptyState
            title="Queue is clear"
            description="No flagged content pending review."
            icon={ShieldAlert}
          />
        ) : (
          <div className="grid gap-4 sm:grid-cols-2 lg:grid-cols-3">
            {filtered.map((moment) => (
              <div key={moment.id} className="overflow-hidden rounded-xl border bg-white shadow-sm">
                <div className="flex aspect-video items-center justify-center bg-gray-100">
                  {moment.type === 'video' ? (
                    <Video className="h-12 w-12 text-gray-400" />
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
                <div className="space-y-2 p-4">
                  <div className="flex items-center justify-between">
                    <p className="font-medium">{moment.senderName}</p>
                    <Badge variant="secondary">{moment.type}</Badge>
                  </div>
                  <p className="text-sm text-gray-500">
                    {displayField(groupsMap.get(moment.groupId), 'Unknown group')}
                  </p>
                  {moment.flagReason && (
                    <p className="text-sm text-red-600">Reason: {moment.flagReason}</p>
                  )}
                  <p className="text-xs text-gray-400">{formatDate(moment.createdAt)}</p>
                  <div className="flex gap-2 pt-2">
                    <Button variant="outline" size="sm" className="flex-1" onClick={() => handleApprove(moment)}>
                      <Check className="mr-1 h-4 w-4" /> Approve
                    </Button>
                    <Button
                      variant="destructive"
                      size="sm"
                      className="flex-1"
                      onClick={() => setRemoveTarget(moment)}
                    >
                      <Trash2 className="mr-1 h-4 w-4" /> Remove
                    </Button>
                  </div>
                </div>
              </div>
            ))}
          </div>
        )}

        <ConfirmDialog
          open={!!removeTarget}
          title="Remove content?"
          description="This will permanently delete this media from storage and Firestore."
          confirmLabel="Remove"
          destructive
          loading={actionLoading}
          onConfirm={() => removeTarget && handleRemove(removeTarget)}
          onCancel={() => setRemoveTarget(null)}
        />
      </AdminShell>
    </AdminGuard>
  );
}
