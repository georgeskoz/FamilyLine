'use client';

import { useState, useEffect, useRef } from 'react';
import { useRouter } from 'next/navigation';
import Link from 'next/link';
import { signOut, updateProfile } from 'firebase/auth';
import {
  getAuthInstance,
  useFamilyGroups,
  FamilyGroup,
  uploadProfilePhoto,
  ensureUserProfile,
  minorFieldsFromDateOfBirth,
  calcAge,
} from '@familyline/shared';
import {
  Ban,
  Bell,
  Camera,
  ChevronRight,
  CircleHelp,
  FileText,
  Image as ImageIcon,
  Images,
  Lock,
  LogOut,
  Phone,
  User,
} from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { Avatar } from '@/components/Avatar';
import { BlockedPeople } from '@/components/BlockedPeople';
import { DeleteAccount } from '@/components/DeleteAccount';
import { MyGroupsSection } from '@/components/MyGroupsSection';
import { InviteMemberModal } from '@/components/InviteMemberModal';
import { Toast } from '@/components/Toast';
import { useAuthContext } from '@/components/AuthProvider';
import { friendlyError } from '@/lib/friendlyError';
import { PRIVACY_URL, RULES_URL, SUPPORT_URL, TERMS_URL } from '@/lib/site';

const HELP_LINKS = [
  { href: SUPPORT_URL, label: 'Get help', icon: CircleHelp },
  { href: PRIVACY_URL, label: 'Privacy', icon: Lock },
  { href: TERMS_URL, label: 'Terms', icon: FileText },
  { href: RULES_URL, label: 'Community rules', icon: FileText },
];

export default function SettingsPage() {
  const router = useRouter();
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const { groups } = useFamilyGroups(firebaseUser?.uid, authReady);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const [photoMenu, setPhotoMenu] = useState(false);

  const openPhoto = (capture?: 'user') => {
    const input = fileInputRef.current;
    if (!input) return;
    input.accept = 'image/*';
    if (capture) input.setAttribute('capture', capture);
    else input.removeAttribute('capture');
    setPhotoMenu(false);
    input.click();
  };
  const [displayName, setDisplayName] = useState('');
  const [phone, setPhone] = useState('');
  const [dateOfBirth, setDateOfBirth] = useState('');
  const notifications = userProfile?.notificationsEnabled ?? true;
  const [saving, setSaving] = useState(false);
  const [uploadingPhoto, setUploadingPhoto] = useState(false);
  const [saveError, setSaveError] = useState('');
  const [copiedCode, setCopiedCode] = useState<string | null>(null);
  const [inviteGroup, setInviteGroup] = useState<FamilyGroup | null>(null);
  const [successToast, setSuccessToast] = useState('');
  const [editingProfile, setEditingProfile] = useState(false);

  useEffect(() => {
    setDisplayName(userProfile?.displayName ?? '');
    setPhone(userProfile?.phone ?? '');
    setDateOfBirth(userProfile?.dateOfBirth ?? '');
  }, [userProfile?.displayName, userProfile?.phone, userProfile?.dateOfBirth]);

  const handleSaveProfile = async () => {
    if (!firebaseUser) return;
    setSaving(true);
    setSaveError('');
    try {
      await updateProfile(firebaseUser, { displayName });
      await ensureUserProfile(firebaseUser, {
        displayName,
        phone: phone.trim(),
        email: firebaseUser.email ?? userProfile?.email ?? '',
        ...(dateOfBirth ? minorFieldsFromDateOfBirth(dateOfBirth) : {}),
      });
      setSuccessToast('Saved');
    } catch (err) {
      setSaveError(
        friendlyError(
          err,
          'We couldn’t save that. If you’re under 18, only a FamilyLine admin can change your date of birth.'
        )
      );
    } finally {
      setSaving(false);
    }
  };

  const handlePhotoChange = async (event: React.ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    event.target.value = '';
    if (!file || !firebaseUser) return;

    setUploadingPhoto(true);
    setSaveError('');
    try {
      await uploadProfilePhoto(firebaseUser, file);
      setSuccessToast('Profile photo updated');
    } catch (err) {
      setSaveError(friendlyError(err, 'We couldn’t change your photo. Please try again.'));
    } finally {
      setUploadingPhoto(false);
    }
  };

  const toggleNotifications = async () => {
    if (!firebaseUser) return;
    try {
      await ensureUserProfile(firebaseUser, { notificationsEnabled: !notifications });
    } catch {
      setSuccessToast('We couldn’t save that. Please try again.');
    }
  };

  const handleLogout = async () => {
    if (!window.confirm('Sign out of FamilyLine?')) return;
    await signOut(getAuthInstance());
    router.replace('/welcome');
  };

  const copyInviteCode = async (code: string) => {
    try {
      await navigator.clipboard.writeText(code);
    } catch {
      const textarea = document.createElement('textarea');
      textarea.value = code;
      document.body.appendChild(textarea);
      textarea.select();
      document.execCommand('copy');
      document.body.removeChild(textarea);
    }
    setCopiedCode(code);
    setSuccessToast('Code copied');
    window.setTimeout(() => setCopiedCode(null), 2000);
  };

  return (
    <AuthGuard>
      <AppShell hideHeader>
        <section className="card mb-4 text-center">
          <div className="relative mx-auto mb-4 w-fit">
            <Avatar
              name={userProfile?.displayName ?? 'U'}
              photoURL={userProfile?.photoURL}
              size="xl"
              className="mx-auto bg-brand/10 text-brand ring-4 ring-brand/10"
            />
            <button
              type="button"
              onClick={() => setPhotoMenu((open) => !open)}
              disabled={uploadingPhoto}
              className="absolute bottom-1 right-1 flex h-9 w-9 items-center justify-center rounded-full bg-brand text-white shadow"
              aria-label="Change profile photo"
            >
              <Camera className="h-4 w-4" />
            </button>
            {photoMenu && (
              <div className="absolute left-1/2 top-full z-10 mt-2 w-44 -translate-x-1/2 rounded-xl bg-white p-1 text-left shadow-lg ring-1 ring-navy/10">
                <button
                  type="button"
                  className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-sm text-navy hover:bg-navy/5"
                  onClick={() => openPhoto('user')}
                >
                  <Camera className="h-4 w-4" /> Take photo
                </button>
                <button
                  type="button"
                  className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-sm text-navy hover:bg-navy/5"
                  onClick={() => openPhoto()}
                >
                  <ImageIcon className="h-4 w-4" /> Photo library
                </button>
              </div>
            )}
            <input
              ref={fileInputRef}
              type="file"
              accept="image/*"
              className="hidden"
              onChange={handlePhotoChange}
            />
          </div>
          <h2 className="text-xl font-bold text-navy">{userProfile?.displayName}</h2>
          <p className="mt-1 text-sm text-navy/50">{userProfile?.email}</p>
          <button
            type="button"
            onClick={() => setEditingProfile(!editingProfile)}
            className="btn-navy mt-4 w-full"
          >
            {editingProfile ? 'Close' : 'Change my details'}
          </button>
        </section>

        {editingProfile && (
          <section className="card mb-4 space-y-4">
            <p className="section-label">About you</p>
            <div>
              <label className="mb-1 flex items-center gap-2 text-sm font-medium text-navy/70">
                <User className="h-4 w-4" />
                Your name
              </label>
              <input
                type="text"
                value={displayName}
                onChange={(e) => setDisplayName(e.target.value)}
                className="input-field"
              />
            </div>
            <div>
              <label className="mb-1 flex items-center gap-2 text-sm font-medium text-navy/70">
                <Phone className="h-4 w-4" />
                Phone number (optional)
              </label>
              <input
                type="tel"
                placeholder="+1 555 123 4567"
                value={phone}
                onChange={(e) => setPhone(e.target.value)}
                className="input-field"
              />
            </div>
            <div>
              <label className="mb-1 block text-sm font-medium text-navy/70">Date of birth</label>
              <input
                type="date"
                value={dateOfBirth}
                onChange={(e) => setDateOfBirth(e.target.value)}
                className="input-field"
              />
              {dateOfBirth && calcAge(dateOfBirth) !== null && (
                <p className="mt-1 text-xs text-navy/50">Age {calcAge(dateOfBirth)}</p>
              )}
            </div>
            {saveError && (
              <div className="rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700">{saveError}</div>
            )}
            <button
              type="button"
              onClick={handleSaveProfile}
              disabled={saving || uploadingPhoto}
              className="btn-navy w-full"
            >
              {saving ? 'Saving…' : 'Save changes'}
            </button>
          </section>
        )}

        <p className="section-label mb-3">{groups.length > 1 ? 'Your families' : 'Your family'}</p>
        {firebaseUser && (
          <MyGroupsSection
            groups={groups}
            uid={firebaseUser.uid}
            onInvite={setInviteGroup}
            onCopyInviteCode={copyInviteCode}
            copiedCode={copiedCode}
            onToast={setSuccessToast}
          />
        )}

        <p className="section-label mb-3 mt-6">More</p>
        <section className="card mb-6 divide-y divide-navy/10 p-0">
          <div className="flex items-center gap-3 px-4 py-4">
            <span className="flex h-10 w-10 items-center justify-center rounded-full bg-brand/10 text-brand">
              <Bell className="h-5 w-5" />
            </span>
            <div className="flex-1">
              <p className="font-semibold text-navy">Phone app alerts</p>
              <p className="text-xs text-navy/50">Show calls and the doorbell on your phone</p>
            </div>
            <button
              type="button"
              onClick={() => void toggleNotifications()}
              role="switch"
              aria-checked={notifications}
              className={`relative h-7 w-12 rounded-full transition-colors ${
                notifications ? 'bg-brand' : 'bg-navy/20'
              }`}
              aria-label="Phone app alerts"
            >
              <span
                className={`absolute top-0.5 h-6 w-6 rounded-full bg-white shadow transition-transform ${
                  notifications ? 'left-5' : 'left-0.5'
                }`}
              />
            </button>
          </div>
          <Link
            href="/gallery"
            className="flex items-center gap-3 px-4 py-4 transition hover:bg-surface"
          >
            <span className="flex h-10 w-10 items-center justify-center rounded-full bg-brand/10 text-brand">
              <Images className="h-5 w-5" />
            </span>
            <div className="flex-1">
              <p className="font-semibold text-navy">Photo albums</p>
              <p className="text-xs text-navy/50">Photos and videos your family shares</p>
            </div>
            <ChevronRight className="h-5 w-5 text-navy/30" />
          </Link>
        </section>

        <p className="section-label mb-3 mt-6">Help and safety</p>
        <section className="card mb-6 divide-y divide-navy/10 p-0">
          <div className="flex items-start gap-3 px-4 py-4">
            <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-brand/10 text-brand">
              <Ban className="h-5 w-5" />
            </span>
            <BlockedPeople people={userProfile?.blockedPeople ?? {}} />
          </div>
          {HELP_LINKS.map(({ href, label, icon: Icon }) => (
            <a
              key={href}
              href={href}
              target="_blank"
              rel="noreferrer"
              className="flex items-center gap-3 px-4 py-4 transition hover:bg-surface"
            >
              <span className="flex h-10 w-10 items-center justify-center rounded-full bg-brand/10 text-brand">
                <Icon className="h-5 w-5" />
              </span>
              <span className="flex-1 font-semibold text-navy">{label}</span>
              <ChevronRight className="h-5 w-5 text-navy/30" />
            </a>
          ))}
        </section>

        <button
          type="button"
          onClick={handleLogout}
          className="btn-secondary flex w-full items-center justify-center gap-2 text-red-600"
        >
          <LogOut className="h-5 w-5" />
          Sign out
        </button>

        {firebaseUser && <DeleteAccount user={firebaseUser} />}

        {inviteGroup && (
          <InviteMemberModal
            open={Boolean(inviteGroup)}
            groupName={inviteGroup.name}
            inviteCode={inviteGroup.inviteCode}
            groupId={inviteGroup.id}
            adminUid={inviteGroup.adminUid}
            onClose={() => setInviteGroup(null)}
            onCopied={() => setSuccessToast('Code copied')}
          />
        )}

        <Toast
          message={successToast}
          open={Boolean(successToast)}
          onClose={() => setSuccessToast('')}
        />
      </AppShell>
    </AuthGuard>
  );
}
