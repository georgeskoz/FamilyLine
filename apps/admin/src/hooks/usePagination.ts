'use client';

import { useCallback, useMemo, useState } from 'react';

export function usePagination<T>(items: T[], pageSize = 20) {
  const [page, setPage] = useState(1);

  const totalPages = Math.max(1, Math.ceil(items.length / pageSize));

  const paginatedItems = useMemo(() => {
    const safePage = Math.min(page, totalPages);
    const start = (safePage - 1) * pageSize;
    return items.slice(start, start + pageSize);
  }, [items, page, pageSize, totalPages]);

  const resetPage = useCallback(() => setPage(1), []);

  return {
    page,
    setPage,
    totalPages,
    paginatedItems,
    resetPage,
    pageSize,
    totalItems: items.length,
  };
}
