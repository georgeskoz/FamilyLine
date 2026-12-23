'use client';

import { ReactNode, useState } from 'react';
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table';
import { Pagination } from './Pagination';

export interface Column<T> {
  label: string;
  cell: (item: T) => ReactNode;
}

interface DataListProps<T> {
  items: T[];
  itemKey: (item: T) => string;
  /** The first column is the heading of each card on small screens. */
  columns: Column<T>[];
  actions?: (item: T) => ReactNode;
  pageSize?: number;
}

/** A table on wide screens and a stack of cards on phones and small laptops. */
export function DataList<T>({ items, itemKey, columns, actions, pageSize = 20 }: DataListProps<T>) {
  const [requestedPage, setPage] = useState(1);
  const totalPages = Math.max(1, Math.ceil(items.length / pageSize));
  const page = Math.min(requestedPage, totalPages);
  const shown = items.slice((page - 1) * pageSize, page * pageSize);
  const [heading, ...details] = columns;

  return (
    <div className="overflow-hidden rounded-xl border bg-white shadow-sm">
      <ul className="divide-y xl:hidden">
        {shown.map((item) => (
          <li key={itemKey(item)} className="space-y-3 p-4">
            <div className="text-base">{heading.cell(item)}</div>
            <dl className="space-y-1.5 text-sm">
              {details.map((column) => (
                <div key={column.label} className="flex items-start justify-between gap-4">
                  <dt className="shrink-0 text-gray-500">{column.label}</dt>
                  <dd className="min-w-0 break-words text-right">{column.cell(item)}</dd>
                </div>
              ))}
            </dl>
            {actions && <div className="flex flex-wrap gap-2 empty:hidden">{actions(item)}</div>}
          </li>
        ))}
      </ul>
      <div className="hidden xl:block">
        <Table>
          <TableHeader>
            <TableRow>
              {columns.map((column) => (
                <TableHead key={column.label}>{column.label}</TableHead>
              ))}
              {actions && (
                <TableHead>
                  <span className="sr-only">Actions</span>
                </TableHead>
              )}
            </TableRow>
          </TableHeader>
          <TableBody>
            {shown.map((item) => (
              <TableRow key={itemKey(item)}>
                {columns.map((column) => (
                  <TableCell key={column.label}>{column.cell(item)}</TableCell>
                ))}
                {actions && (
                  <TableCell>
                    <div className="flex justify-end gap-2">{actions(item)}</div>
                  </TableCell>
                )}
              </TableRow>
            ))}
          </TableBody>
        </Table>
      </div>
      <Pagination
        page={page}
        totalPages={totalPages}
        totalItems={items.length}
        pageSize={pageSize}
        onPageChange={setPage}
      />
    </div>
  );
}
