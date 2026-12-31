'use client';

import { useState } from 'react';

interface AvatarProps {
  name: string;
  photoURL?: string | null;
  size?: 'sm' | 'md' | 'lg' | 'xl';
  className?: string;
}

const SIZE_CLASSES: Record<NonNullable<AvatarProps['size']>, string> = {
  sm: 'h-9 w-9 text-sm',
  md: 'h-11 w-11 text-base',
  lg: 'h-14 w-14 text-xl',
  xl: 'h-32 w-32 text-4xl',
};

export function Avatar({ name, photoURL, size = 'md', className = '' }: AvatarProps) {
  const [failedPhoto, setFailedPhoto] = useState<string | null>(null);
  const initial = (name || 'U').charAt(0).toUpperCase();
  const showImage = Boolean(photoURL) && failedPhoto !== photoURL;

  return (
    <div
      className={`relative flex shrink-0 items-center justify-center overflow-hidden rounded-full bg-accent/15 font-semibold text-accent ${SIZE_CLASSES[size]} ${className}`}
      aria-hidden={!showImage}
    >
      {showImage ? (
        // eslint-disable-next-line @next/next/no-img-element
        <img
          src={photoURL!}
          alt=""
          className="h-full w-full object-cover"
          onError={() => setFailedPhoto(photoURL!)}
        />
      ) : (
        <span>{initial}</span>
      )}
    </div>
  );
}
