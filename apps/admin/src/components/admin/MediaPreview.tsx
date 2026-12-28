/* eslint-disable @next/next/no-img-element */
import { ImageOff } from 'lucide-react';

interface MediaPreviewProps {
  type: 'photo' | 'video' | 'voice';
  url: string;
  description: string;
}

/** Shows a photo, or plays a video or voice message, so it can be judged. */
export function MediaPreview({ type, url: address, description }: MediaPreviewProps) {
  // Members wrote the address, so it must not be able to run as a script.
  const url = address.startsWith('https://') ? address : '';
  return (
    <div className="flex aspect-video items-center justify-center bg-gray-100">
      {!url ? (
        <p className="flex items-center gap-2 text-sm text-gray-500">
          <ImageOff className="h-5 w-5" /> The file is missing
        </p>
      ) : type === 'video' ? (
        <video
          src={url}
          controls
          playsInline
          preload="metadata"
          className="h-full w-full bg-black"
        />
      ) : type === 'voice' ? (
        <audio src={url} controls preload="none" className="w-full px-4" />
      ) : (
        <a href={url} target="_blank" rel="noopener noreferrer" className="h-full w-full">
          <img src={url} alt={description} className="h-full w-full object-contain" />
        </a>
      )}
    </div>
  );
}
