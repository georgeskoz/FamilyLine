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
  Bell,
  Camera,
  ChevronRight,
  Image as ImageIcon,
  Images,
  LogOut,
  Phone,
  ShieldCheck,
  User,
  Users,
} from 'lucide-react';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { Avatar } from '@/components/Avatar';
import { MyGroupsSection } from '@/components/MyGroupsSection';
import { InviteMemberModal } from '@/components/InviteMemberModal';
import { Toast } from '@/components/Toast';
import { useAuthContext } from '@/components/AuthProvider';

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
  const [notifications, setNotifications] = useState(true);
  const [saving, setSaving] = useState(false);
  const [uploadingPhoto, setUploadingPhoto] = useState(false);
  const [saveError, setSaveError] = useState('');
  const [copiedCode, setCopiedCode] = useState<string | null>(null);
  const [inviteGroup, setInviteGroup] = useState<FamilyGroup | null>(null);
  const [successToast, setSuccessToast] = useState('');
  const [editingProfile, setEditingProfile] = useState(false);
  const isAdmin = groups.some((g) => g.adminUid === firebaseUser?.uid);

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
      setSuccessToast('Profile saved');
    } catch (err) {
      setSaveError(err instanceof Error ? err.message : 'Could not save profile.');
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
      setSaveError(err instanceof Error ? err.message : 'Could not upload photo.');
    } finally {
      setUploadingPhoto(false);
    }
  };

  const handleLogout = async () => {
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
    setSuccessToast('Invite code copied');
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
                <button type="button" className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-sm text-navy hover:bg-navy/5" onClick={() => openPhoto('user')}>
                  <Camera className="h-4 w-4" /> Take photo
                </button>
                <button type="button" className="flex w-full items-center gap-2 rounded-lg px-3 py-2 text-sm text-navy hover:bg-navy/5" onClick={() => openPhoto()}>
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
          <p className="mt-1 text-sm text-navy/50">
            {isAdmin ? 'Family Administrator' : 'Family Member'}
            {userProfile?.email ? ` · ${userProfile.email}` : ''}
          </p>
          <button
            type="button"
            onClick={() => setEditingProfile(!editingProfile)}
            className="btn-navy mt-4 w-full"
          >
            {editingProfile ? 'Close Profile Editor' : 'Edit Profile Details'}
          </button>
        </section>

        {editingProfile && (
          <section className="card mb-4 space-y-4">
            <p className="section-label">Personal Information</p>
            <div>
              <label className="mb-1 flex items-center gap-2 text-sm font-medium text-navy/70">
                <User className="h-4 w-4" />
                Display Name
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
                Phone Number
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
              <label className="mb-1 block text-sm font-medium text-navy/70">Date of Birth</label>
              <input
                type="date"
                value={dateOfBirth}
                onChange={(e) => setDateOfBirth(e.target.value)}
                className="input-field"
              />
              {dateOfBirth && calcAge(dateOfBirth) !== null && (
                <p className="mt-1 text-xs text-navy/50">
                  Age {calcAge(dateOfBirth)}
                </p>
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
              {saving ? 'Saving...' : 'Save Profile'}
            </button>
          </section>
        )}

        <div className="mb-6 flex items-center gap-3 rounded-xl bg-emerald-800 px-4 py-3 text-white">
          <ShieldCheck className="h-6 w-6 shrink-0 text-emerald-300" />
          <div className="flex-1">
            <p className="font-semibold text-emerald-100">End-to-End Encrypted</p>
            <p className="text-xs text-emerald-200/80">
              All calls and moments are private to your family
            </p>
          </div>
          <ChevronRight className="h-5 w-5 text-emerald-300" />
        </div>

        <p className="section-label mb-3">Family Administration</p>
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

        <p className="section-label mb-3 mt-6">Preferences</p>
        <section className="card mb-6 divide-y divide-navy/10 p-0">
          <div className="flex items-center gap-3 px-4 py-4">
            <span className="flex h-10 w-10 items-center justify-center rounded-full bg-brand/10 text-brand">
              <Bell className="h-5 w-5" />
            </span>
            <div className="flex-1">
              <p className="font-semibold text-navy">Notifications</p>
              <p className="text-xs text-navy/50">Calls, Moments, and Reminders</p>
            </div>
            <button
              type="button"
              onClick={() => setNotifications(!notifications)}
              className={`relative h-7 w-12 rounded-full transition-colors ${
                notifications ? 'bg-brand' : 'bg-navy/20'
              }`}
              aria-label="Toggle notifications"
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
              <p className="font-semibold text-navy">Photo Gallery</p>
              <p className="text-xs text-navy/50">Albums and shared memories</p>
            </div>
            <ChevronRight className="h-5 w-5 text-navy/30" />
          </Link>
          <Link
            href="/"
            className="flex items-center gap-3 px-4 py-4 transition hover:bg-surface"
          >
            <span className="flex h-10 w-10 items-center justify-center rounded-full bg-brand/10 text-brand">
              <Users className="h-5 w-5" />
            </span>
            <div className="flex-1">
              <p className="font-semibold text-navy">Manage Family Group</p>
              <p className="text-xs text-navy/50">Add members, set roles</p>
            </div>
            <ChevronRight className="h-5 w-5 text-navy/30" />
          </Link>
        </section>

        <button
          type="button"
          onClick={handleLogout}
          className="btn-secondary flex w-full items-center justify-center gap-2 text-red-600"
        >
          <LogOut className="h-5 w-5" />
          Log Out
        </button>

        {inviteGroup && (
          <InviteMemberModal
            open={Boolean(inviteGroup)}
            groupName={inviteGroup.name}
            inviteCode={inviteGroup.inviteCode}
            groupId={inviteGroup.id}
            adminUid={inviteGroup.adminUid}
            onClose={() => setInviteGroup(null)}
            onCopied={() => setSuccessToast('Invite code copied')}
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
