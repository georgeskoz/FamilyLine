'use client';

import { useState, FormEvent } from 'react';
import { addDoc, collection } from 'firebase/firestore';
import {
  AnnouncementCategory,
  AnnouncementEventDetails,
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
  const [honoreeNames, setHonoreeNames] = useState('');
  const [eventDate, setEventDate] = useState('');
  const [eventTimeText, setEventTimeText] = useState('');
  const [ceremonyLocation, setCeremonyLocation] = useState('');
  const [ceremonyTime, setCeremonyTime] = useState('');
  const [receptionLocation, setReceptionLocation] = useState('');
  const [receptionTime, setReceptionTime] = useState('');
  const [locationName, setLocationName] = useState('');
  const [locationAddress, setLocationAddress] = useState('');
  const [visitationLocation, setVisitationLocation] = useState('');
  const [visitationTime, setVisitationTime] = useState('');
  const [burialLocation, setBurialLocation] = useState('');
  const [flowersOrDonations, setFlowersOrDonations] = useState('');
  const [rsvpEnabled, setRsvpEnabled] = useState(true);
  const [saving, setSaving] = useState(false);
  const [error, setError] = useState('');

  const buildEventDetails = (): AnnouncementEventDetails | undefined => {
    // Midday, so relatives in nearby time zones see the same date.
    const eventDateMs = eventDate ? new Date(`${eventDate}T12:00`).getTime() : undefined;
    const details: AnnouncementEventDetails = {
      rsvpEnabled:
        rsvpEnabled &&
        (category === 'wedding' ||
          category === 'celebration' ||
          category === 'passing' ||
          category === 'custom'),
      eventDateMs: Number.isFinite(eventDateMs) ? eventDateMs : undefined,
      eventTimeText: eventTimeText.trim() || undefined,
      honoreeNames: honoreeNames.trim() || undefined,
      ceremonyLocation: ceremonyLocation.trim() || undefined,
      ceremonyTime: ceremonyTime.trim() || undefined,
      receptionLocation: receptionLocation.trim() || undefined,
      receptionTime: receptionTime.trim() || undefined,
      locationName: locationName.trim() || undefined,
      locationAddress: locationAddress.trim() || undefined,
      visitationLocation: visitationLocation.trim() || undefined,
      visitationTime: visitationTime.trim() || undefined,
      burialLocation: burialLocation.trim() || undefined,
      flowersOrDonations: flowersOrDonations.trim() || undefined,
    };
    const hasContent = Object.entries(details).some(([key, value]) => {
      if (key === 'rsvpEnabled') return Boolean(value);
      return value !== undefined && value !== '';
    });
    if (!hasContent) return undefined;
    // Firestore refuses to save fields that are undefined.
    return Object.fromEntries(
      Object.entries(details).filter(([, value]) => value !== undefined)
    ) as AnnouncementEventDetails;
  };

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
      const eventDetails = buildEventDetails();
      await addDoc(collection(getDb(), 'announcements'), {
        groupId,
        groupName,
        authorUid,
        authorName,
        title: trimmedTitle,
        body: body.trim(),
        category,
        ...(category === 'custom' ? { customTitle: trimmedCustom } : {}),
        ...(eventDetails ? { eventDetails } : {}),
        pinned: true,
        media: [],
        createdAt: Date.now(),
      });
      setTitle('');
      setBody('');
      setCustomTitle('');
      setHonoreeNames('');
      setEventDate('');
      setEventTimeText('');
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
              onClick={() => {
                setCategory(value);
                setRsvpEnabled(value !== 'birth');
              }}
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
          placeholder={
            category === 'wedding'
              ? 'Maya & James are getting married'
              : category === 'celebration'
                ? "Maya's birthday party"
                : category === 'passing'
                  ? 'In loving memory of Grandma Rose'
                  : 'Share the news with your family'
          }
          className="input-field"
        />
      </div>

      <div>
        <label className="mb-1 block text-sm font-semibold text-navy">
          {category === 'wedding'
            ? 'Couple names'
            : category === 'celebration'
              ? 'Birthday person'
              : category === 'passing'
                ? 'Name of loved one'
                : category === 'birth'
                  ? 'Baby name'
                  : 'Who is this for?'}
        </label>
        <input
          value={honoreeNames}
          onChange={(e) => setHonoreeNames(e.target.value)}
          className="input-field"
          placeholder={category === 'wedding' ? 'Maya & James' : 'Optional'}
        />
      </div>

      <div className="grid gap-3 sm:grid-cols-2">
        <div>
          <label className="mb-1 block text-sm font-semibold text-navy">Date</label>
          <input
            type="date"
            value={eventDate}
            onChange={(e) => setEventDate(e.target.value)}
            className="input-field"
          />
        </div>
        <div>
          <label className="mb-1 block text-sm font-semibold text-navy">Time</label>
          <input
            value={eventTimeText}
            onChange={(e) => setEventTimeText(e.target.value)}
            className="input-field"
            placeholder="2:00 PM"
          />
        </div>
      </div>

      {category === 'wedding' && (
        <div className="grid gap-3 sm:grid-cols-2">
          <input
            value={ceremonyLocation}
            onChange={(e) => setCeremonyLocation(e.target.value)}
            className="input-field"
            placeholder="Ceremony location"
          />
          <input
            value={ceremonyTime}
            onChange={(e) => setCeremonyTime(e.target.value)}
            className="input-field"
            placeholder="Ceremony time"
          />
          <input
            value={receptionLocation}
            onChange={(e) => setReceptionLocation(e.target.value)}
            className="input-field"
            placeholder="Restaurant / reception"
          />
          <input
            value={receptionTime}
            onChange={(e) => setReceptionTime(e.target.value)}
            className="input-field"
            placeholder="Reception time"
          />
        </div>
      )}

      {(category === 'celebration' || category === 'custom' || category === 'birth') && (
        <div className="grid gap-3 sm:grid-cols-2">
          <input
            value={locationName}
            onChange={(e) => setLocationName(e.target.value)}
            className="input-field"
            placeholder={category === 'birth' ? 'Hospital / place' : 'Venue'}
          />
          <input
            value={locationAddress}
            onChange={(e) => setLocationAddress(e.target.value)}
            className="input-field"
            placeholder="Address (optional)"
          />
        </div>
      )}

      {category === 'passing' && (
        <div className="space-y-3">
          <div className="grid gap-3 sm:grid-cols-2">
            <input
              value={visitationLocation}
              onChange={(e) => setVisitationLocation(e.target.value)}
              className="input-field"
              placeholder="Visitation / viewing"
            />
            <input
              value={visitationTime}
              onChange={(e) => setVisitationTime(e.target.value)}
              className="input-field"
              placeholder="Visitation time"
            />
            <input
              value={ceremonyLocation}
              onChange={(e) => setCeremonyLocation(e.target.value)}
              className="input-field"
              placeholder="Funeral / memorial service"
            />
            <input
              value={ceremonyTime}
              onChange={(e) => setCeremonyTime(e.target.value)}
              className="input-field"
              placeholder="Service time"
            />
            <input
              value={burialLocation}
              onChange={(e) => setBurialLocation(e.target.value)}
              className="input-field"
              placeholder="Burial / graveside (optional)"
            />
            <input
              value={receptionLocation}
              onChange={(e) => setReceptionLocation(e.target.value)}
              className="input-field"
              placeholder="Reception afterward"
            />
          </div>
          <input
            value={flowersOrDonations}
            onChange={(e) => setFlowersOrDonations(e.target.value)}
            className="input-field"
            placeholder="Flowers / donations note"
          />
        </div>
      )}

      {category !== 'birth' && (
        <label className="flex items-center gap-2 text-sm font-semibold text-navy">
          <input
            type="checkbox"
            checked={rsvpEnabled}
            onChange={(e) => setRsvpEnabled(e.target.checked)}
            className="h-4 w-4"
          />
          Ask family to RSVP (attendance + guest count)
        </label>
      )}

      <div>
        <label htmlFor="announcementBody" className="mb-1 block text-sm font-semibold text-navy">
          Message
        </label>
        <textarea
          id="announcementBody"
          value={body}
          onChange={(e) => setBody(e.target.value.slice(0, MAX_ANNOUNCEMENT_BODY_LENGTH))}
          maxLength={MAX_ANNOUNCEMENT_BODY_LENGTH}
          rows={3}
          placeholder="Add a personal note for the family."
          className="input-field min-h-[90px]"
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
