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
import { friendlyError } from '@/lib/friendlyError';
import { isOffensiveText } from '@/lib/contentFilter';

interface CreateAnnouncementFormProps {
  groupId: string;
  groupName: string;
  authorUid: string;
  authorName: string;
  /** People under 18 may only post to their family. */
  canPostPublicly: boolean;
  onCreated?: () => void;
  onCancel?: () => void;
}

export function CreateAnnouncementForm({
  groupId,
  groupName,
  authorUid,
  authorName,
  canPostPublicly,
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
  const [isPublic, setIsPublic] = useState(false);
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
      setError('Please add a headline.');
      return;
    }
    if (category === 'custom' && !trimmedCustom) {
      setError('Please say what kind of news it is.');
      return;
    }

    const eventDetails = buildEventDetails();
    const texts = [trimmedTitle, body, trimmedCustom, ...Object.values(eventDetails ?? {})];
    if (texts.some((text) => typeof text === 'string' && isOffensiveText(text))) {
      setError(
        'This has words that aren’t allowed on FamilyLine. Please change them and try again.'
      );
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
        ...(eventDetails ? { eventDetails } : {}),
        pinned: true,
        media: [],
        createdAt: Date.now(),
        visibility: canPostPublicly && isPublic ? 'everyone' : 'family',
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
      setError(friendlyError(err, 'We couldn’t share your news. Please try again.'));
    } finally {
      setSaving(false);
    }
  };

  return (
    <form onSubmit={handleSubmit} className="card space-y-4">
      <div>
        <p className="mb-2 text-sm font-bold text-navy">What’s the news about?</p>
        <div className="flex flex-wrap gap-2">
          {CREATE_ANNOUNCEMENT_CATEGORIES.map((value) => (
            <button
              key={value}
              type="button"
              onClick={() => {
                setCategory(value);
                setRsvpEnabled(value !== 'birth');
              }}
              className={`min-h-touch rounded-full px-4 text-sm font-semibold transition ${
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
            What kind of news?
          </label>
          <input
            id="customTitle"
            value={customTitle}
            onChange={(e) =>
              setCustomTitle(e.target.value.slice(0, MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH))
            }
            maxLength={MAX_ANNOUNCEMENT_CUSTOM_TITLE_LENGTH}
            placeholder="Graduation, retirement, reunion…"
            className="input-field"
          />
        </div>
      )}

      <div>
        <label htmlFor="announcementTitle" className="mb-1 block text-sm font-semibold text-navy">
          Headline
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
        <label htmlFor="announcementBody" className="mb-1 block text-sm font-semibold text-navy">
          Message (optional)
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

      <details className="rounded-xl border border-navy/10 bg-white px-4">
        <summary className="flex min-h-touch cursor-pointer items-center py-2 font-semibold text-navy">
          Add the date, place and names (optional)
        </summary>
        <div className="space-y-4 pb-4 pt-2">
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
                placeholder="Ceremony place"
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
                placeholder="Reception place"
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
                placeholder={category === 'birth' ? 'Hospital or place' : 'Place'}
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
                  placeholder="Visitation place"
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
                  placeholder="Service place"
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
                  placeholder="Burial place"
                />
                <input
                  value={receptionLocation}
                  onChange={(e) => setReceptionLocation(e.target.value)}
                  className="input-field"
                  placeholder="Gathering afterwards"
                />
              </div>
              <input
                value={flowersOrDonations}
                onChange={(e) => setFlowersOrDonations(e.target.value)}
                className="input-field"
                placeholder="Flowers or donations"
              />
            </div>
          )}
        </div>
      </details>

      {category !== 'birth' && (
        <label className="flex items-center gap-2 text-sm font-semibold text-navy">
          <input
            type="checkbox"
            checked={rsvpEnabled}
            onChange={(e) => setRsvpEnabled(e.target.checked)}
            className="h-5 w-5"
          />
          Ask who is coming
        </label>
      )}

      {canPostPublicly && (
        <fieldset>
          <legend className="mb-2 text-sm font-bold text-navy">Who can see it?</legend>
          <div className="flex flex-wrap gap-2">
            {[false, true].map((value) => (
              <button
                key={String(value)}
                type="button"
                aria-pressed={isPublic === value}
                onClick={() => setIsPublic(value)}
                className={`min-h-touch rounded-full px-4 text-sm font-semibold transition ${
                  isPublic === value
                    ? 'bg-navy text-white'
                    : 'bg-white text-navy/70 ring-1 ring-navy/10'
                }`}
              >
                {value ? 'Everyone on FamilyLine' : 'My family'}
              </button>
            ))}
          </div>
          <p className="mt-2 text-sm text-navy/70">
            {isPublic
              ? 'Every family will see this, with your name, dates and places. Leave out home addresses and children’s details. Only your family can say if they are coming.'
              : 'Your family and the families linked to it will see this.'}
          </p>
        </fieldset>
      )}

      {error && <p className="text-sm text-red-600">{error}</p>}

      <div className="flex flex-wrap gap-2">
        <button type="submit" disabled={saving} className="btn-navy">
          {saving ? 'Sharing…' : isPublic ? 'Share with everyone' : 'Share with family'}
        </button>
        {onCancel && (
          <button type="button" onClick={onCancel} className="btn-secondary">
            Cancel
          </button>
        )}
      </div>
    </form>
  );
}
