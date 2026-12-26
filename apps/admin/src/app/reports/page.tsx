'use client';

import { useState } from 'react';
import { Report } from '@familyline/shared';
import { Flag } from 'lucide-react';
import { AdminGuard } from '@/components/AdminGuard';
import { AdminShell } from '@/components/Sidebar';
import { Badge } from '@/components/ui/badge';
import { Button } from '@/components/ui/button';
import { ConfirmDialog } from '@/components/admin/ConfirmDialog';
import { DataState } from '@/components/admin/DataState';
import { EmptyState } from '@/components/admin/EmptyState';
import { MediaPreview } from '@/components/admin/MediaPreview';
import { CardSkeletonGrid } from '@/components/admin/Skeletons';
import { useAdminAction } from '@/hooks/useAdminAction';
import { useFamilies, useOpenReports } from '@/hooks/useAdminData';
import { deleteReportedContent, setPersonPaused, settleReport } from '@/lib/adminActions';
import { formatDateTime } from '@/lib/normalize';

const REASONS: Record<Report['reason'], string> = {
  child: 'A child may be at risk',
  violence: 'Violence or threats',
  sexual: 'Nudity or sexual content',
  bullying: 'Bullying or hate',
  other: 'Something else',
};

const TARGETS: Record<Report['targetType'], string> = {
  moment: 'Shared in Moments',
  media: 'Album photo or video',
  announcement: 'Family news',
  message: 'Private message',
  person: 'This person',
};

const canDelete = (r: Report) => ['moment', 'media', 'announcement'].includes(r.targetType);

type Choice = { report: Report; action: 'delete' | 'pause' };

export default function ReportsPage() {
  const reports = useOpenReports();
  const families = useFamilies();
  const { busy, run } = useAdminAction();
  const [choice, setChoice] = useState<Choice | null>(null);

  // A child at risk comes first, then whoever has waited longest.
  const items = [...(reports.data ?? [])].sort(
    (a, b) =>
      Number(b.reason === 'child') - Number(a.reason === 'child') || a.createdAt - b.createdAt
  );

  const settle = (report: Report) =>
    run({
      work: () => settleReport(report.id),
      success: 'Report closed',
      failure: 'That didn’t work. Please try again.',
      action: 'close_report',
      targetType: 'report',
      targetId: report.id,
      details: `Closed a report about ${report.reportedName}`,
    });

  const confirm = async () => {
    if (!choice) return;
    const { report, action } = choice;
    const done = await run(
      action === 'delete'
        ? {
            work: () => deleteReportedContent(report),
            success: 'Deleted, and the report is closed',
            failure: 'It was not deleted. Please try again.',
            action: 'delete_reported',
            targetType: report.targetType,
            targetId: report.targetId,
            details: `Deleted something reported from ${report.reportedName}`,
          }
        : {
            work: async () => {
              await setPersonPaused(report.reportedUid, true);
              await settleReport(report.id);
            },
            success: `${report.reportedName} is paused, and the report is closed`,
            failure: 'That didn’t work. Please try again.',
            action: 'suspend_user',
            targetType: 'user',
            targetId: report.reportedUid,
            details: `Paused ${report.reportedName} after a report`,
          }
    );
    if (done) setChoice(null);
  };

  return (
    <AdminGuard>
      <AdminShell
        title="Reports"
        intro="What members reported from the app. The app promises an answer within 24 hours."
      >
        <DataState sources={[reports, families]} skeleton={<CardSkeletonGrid count={3} />}>
          {items.length === 0 ? (
            <EmptyState title="No reports are waiting" icon={Flag} />
          ) : (
            <div className="grid gap-4 md:grid-cols-2 xl:grid-cols-3">
              {items.map((report) => (
                <article
                  key={report.id}
                  className="flex flex-col overflow-hidden rounded-xl border bg-white shadow-sm"
                >
                  {report.mediaType && (
                    <MediaPreview
                      type={report.mediaType}
                      url={report.mediaUrl}
                      description={`Reported, from ${report.reportedName}`}
                    />
                  )}
                  <div className="flex flex-1 flex-col gap-2 p-4">
                    <Badge
                      variant={report.reason === 'child' ? 'destructive' : 'secondary'}
                      className="self-start"
                    >
                      {REASONS[report.reason] ?? REASONS.other}
                    </Badge>
                    <p className="font-medium">
                      {report.reportedName}
                      <span className="block text-sm font-normal text-gray-500">
                        {TARGETS[report.targetType]} ·{' '}
                        {families.data?.find((f) => f.id === report.groupId)?.name ??
                          'Unknown family'}{' '}
                        · {formatDateTime(report.createdAt)}
                      </span>
                    </p>
                    {report.text && (
                      <blockquote className="whitespace-pre-wrap break-words border-l-4 pl-3 text-sm text-gray-700">
                        {report.text}
                      </blockquote>
                    )}
                    {report.note && (
                      <p className="break-words text-sm text-gray-700">
                        <strong>They wrote:</strong> {report.note}
                      </p>
                    )}
                    <div className="mt-auto flex flex-wrap gap-2 pt-3">
                      <Button
                        variant="outline"
                        size="sm"
                        disabled={busy}
                        onClick={() => settle(report)}
                      >
                        Nothing wrong
                      </Button>
                      {canDelete(report) && (
                        <Button
                          variant="destructive"
                          size="sm"
                          onClick={() => setChoice({ report, action: 'delete' })}
                        >
                          Delete it
                        </Button>
                      )}
                      <Button
                        variant="destructive"
                        size="sm"
                        onClick={() => setChoice({ report, action: 'pause' })}
                      >
                        Pause this person
                      </Button>
                    </div>
                  </div>
                </article>
              ))}
            </div>
          )}
        </DataState>
        <ConfirmDialog
          open={!!choice}
          title={
            choice?.action === 'pause'
              ? `Pause ${choice.report.reportedName}?`
              : 'Delete this for good?'
          }
          description={
            choice?.action === 'pause'
              ? 'They won’t be able to use FamilyLine until you let them back in on the People page.'
              : 'It will disappear for the whole family. This can’t be undone.'
          }
          confirmLabel={choice?.action === 'pause' ? 'Pause' : 'Delete for good'}
          destructive
          loading={busy}
          onConfirm={confirm}
          onCancel={() => setChoice(null)}
        />
      </AdminShell>
    </AdminGuard>
  );
}
