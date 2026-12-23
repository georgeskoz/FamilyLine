import { ReactNode } from 'react';
import { Badge } from '@/components/ui/badge';
import { formatDate } from '@/lib/normalize';
import { KIND_LABELS, SharedItem } from '@/lib/sharedItems';
import { MediaPreview } from './MediaPreview';

interface ContentCardProps {
  item: SharedItem;
  familyName?: string;
  /** Buttons for this item. */
  children: ReactNode;
}

export function ContentCard({ item, familyName = 'Unknown family', children }: ContentCardProps) {
  const label = KIND_LABELS[item.kind];
  return (
    <div className="flex flex-col overflow-hidden rounded-xl border bg-white shadow-sm">
      <MediaPreview
        type={item.kind}
        url={item.url}
        description={`${label} from ${item.personName}`}
      />
      <div className="flex flex-1 flex-col gap-1 p-4">
        <div className="flex items-start justify-between gap-2">
          <p className="font-medium">{item.personName}</p>
          <Badge variant="secondary" className="shrink-0">
            {label}
          </Badge>
        </div>
        {item.caption && <p className="break-words text-sm text-gray-700">{item.caption}</p>}
        <p className="text-sm text-gray-500">
          {familyName} · {formatDate(item.createdAt)}
        </p>
        <div className="mt-auto flex gap-2 pt-3">{children}</div>
      </div>
    </div>
  );
}
