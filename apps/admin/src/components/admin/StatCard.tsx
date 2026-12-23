import Link from 'next/link';
import { LucideIcon } from 'lucide-react';
import { cn } from '@/lib/utils';

interface StatCardProps {
  label: string;
  value: number | string;
  icon: LucideIcon;
  /** Page to open when the card is clicked. */
  href?: string;
  accent?: 'blue' | 'green' | 'orange' | 'red' | 'purple' | 'pink';
}

const accents = {
  blue: 'bg-blue-50 text-blue-600',
  green: 'bg-green-50 text-green-600',
  orange: 'bg-orange-50 text-orange-600',
  red: 'bg-red-50 text-red-600',
  purple: 'bg-purple-50 text-purple-600',
  pink: 'bg-pink-50 text-pink-600',
};

export function StatCard({ label, value, icon: Icon, href, accent = 'blue' }: StatCardProps) {
  const card = (
    <div className="h-full rounded-xl border bg-white p-6 shadow-sm">
      <div className="flex items-center justify-between">
        <div>
          <p className="text-sm font-medium text-gray-500">{label}</p>
          <p className="mt-2 text-3xl font-bold text-gray-900">{value}</p>
        </div>
        <div className={cn('rounded-lg p-3', accents[accent])}>
          <Icon className="h-6 w-6" />
        </div>
      </div>
    </div>
  );

  return href ? (
    <Link href={href} className="block rounded-xl transition-shadow hover:shadow-md">
      {card}
    </Link>
  ) : (
    card
  );
}
