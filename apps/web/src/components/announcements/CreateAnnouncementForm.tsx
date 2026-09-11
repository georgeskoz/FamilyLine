'use client';

import { useState, FormEvent } from 'react';
import { addDoc, collection } from 'firebase/firestore';
import {
  AnnouncementCategory,
  CREATE_ANNOUNCEMENT_CATEGORIES,
  ANNOUNCEMENT_CATEGORY_LABELS,
  MAX_ANNOUNCEMENT_TITLE_LENGTH,
  MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH,
  MAX_ANNOUNCEMENT_BODY_LENGTH,
  getDb,
} from '@familyline/shared';

interface CreateAnnouncementFormProps {
  groupId: string;
  groupName: string;
  authorUid: string;
  authorName: string;
  onCreated?: () => void;
  onCancel?: () => void;
}

export function CreateAnnouncementForm({
  groupId,
  groupName,
  authorUid,
  authorName,
  onCreated,
  onCancel,
}: CreateAnnouncementFormProps) {
  const [category, setCategory] = useState<AnnouncementCategory>('celebration');
  const [customTitle, setCustomTitle] = useState('');
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const handleSubmit = async (e: FormEvent) => {
    e.preventDefault();
    const trimmedTitle = title.trim();
    const trimmedCustom = customTitle.trim();

    if (!trimmedTitle) {
      setError('Please add a title.');
      return;
    }
    if (category === 'custom' && !trimmedCustom) {
      setError('Please add an announcement title for Custom / Other.');
      return;
    }

    setSaving(true);
    setError('');
    try {
      await addDoc(collection(getDb(), 'announcements'), {
        groupId,
        groupName,
        authorUid,
        authorName,
        title: trimmedTitle,
        body: body.trim(),
        category,
        ...(category === 'custom' ? { customTitle: trimmedCustom } : {}),
        pinned: true,
        media: [],
        createdAt: Date.now(),
      });
      setTitle('');
      setBody('');
      setCustomTitle('');
      setCategory('celebration');
      onCreated?.();
    } catch (err) {
      setError(err instanceof Error ? err.message : 'Could not post announcement.');
    } finally {
      setSaving(false);
    }
  };

  return (
    <form onSubmit={handleSubmit} className="card space-y-4">
      <div>
        <p className="mb-2 text-sm font-bold text-navy">Major family event</p>
        <div className="flex flex-wrap gap-2">
          {CREATE_ANNOUNCEMENT_CATEGORIES.map((value) => (
            <button
              key={value}
              type="button"
              onClick={() => setCategory(value)}
              className={`rounded-full px-3 py-1.5 text-sm font-semibold transition ${
                category === value
                  ? 'bg-navy text-white'
                  : 'bg-white text-navy/70 ring-1 ring-navy/10'
              }`}
            >
              {ANNOUNCEMENT_CATEGORY_LABELS[value]}
            </button>
          ))}
        </div>
      </div>

      {category === 'custom' && (
        <div>
          <label htmlFor="customTitle" className="mb-1 block text-sm font-semibold text-navy">
            Announcement title
          </label>
          <input
            id="customTitle"
            value={customTitle}
            onChange={(e) => setCustomTitle(e.target.value.slice(0, MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH))}
            maxLength={MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH}
            placeholder="e.g. Graduation, Retirement, Reunion..."
            className="input-field"
          />
          <p className="mt-1 text-xs text-navy/40">
            {customTitle.length}/{MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH}
          </p>
        </div>
      )}

      <div>
        <label htmlFor="announcementTitle" className="mb-1 block text-sm font-semibold text-navy">
          Title
        </label>
        <input
          id="announcementTitle"
          value={title}
          onChange={(e) => setTitle(e.target.value.slice(0, MAX_ANNOUNCEMENT_TITLE_LENGTH))}
          maxLength={MAX_ANNOUNCEMENT_TITLE_LENGTH}
          placeholder="Baby Maya arrived this morning"
          className="input-field"
        />
      </div>

      <div>
        <label htmlFor="announcementBody" className="mb-1 block text-sm font-semibold text-navy">
          Details
        </label>
        <textarea
          id="announcementBody"
          value={body}
          onChange={(e) => setBody(e.target.value.slice(0, MAX_ANNOUNCEMENT_BODY_LENGTH))}
          maxLength={MAX_ANNOUNCEMENT_BODY_LENGTH}
          rows={4}
          placeholder="Share the news with your family."
          className="input-field min-h-[100px]"
        />
      </div>

      {error && <p className="text-sm text-red-600">{error}</p>}

      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={saving} className="btn-navy px-4 py-2 text-sm">
          {saving ? 'Posting…' : 'Pin announcement'}
        </button>
        {onCancel && (
          <button type="button" onClick={onCancel} className="btn-secondary px-4 py-2 text-sm">
            Cancel
          </button>
        )}
      </div>
    </form>
  );
}
