'use client';

import { useState, useEffect } from 'react';
import {
  Check,
  Copy,
  Mail,
  MessageCircle,
  Phone,
  Timer,
  UserPlus,
  X,
} from 'lucide-react';
import { syncInviteCodeIndex } from '@familyline/shared';

interface InviteMemberModalProps {
  open: boolean;
  groupName: string;
  inviteCode: string;
  groupId: string;
  adminUid: string;
  onClose: () => void;
  onCopied?: () => void;
}

function getAppUrl(): string {
  if (typeof window !== 'undefined' && window.location?.origin) {
    return window.location.origin;
  }
  return 'https://familyline.app';
}

function buildShareMessage(inviteCode: string): string {
  return `Join my family group on FamilyLine! Use invite code: ${inviteCode} at ${getAppUrl()}`;
}

export function InviteMemberModal({
  open,
  groupName,
  inviteCode,
  groupId,
  adminUid,
  onClose,
  onCopied,
}: InviteMemberModalProps) {
  const [copied, setCopied] = useState(false);

  useEffect(() => {
    if (!open || !groupId || !inviteCode) return;
    void syncInviteCodeIndex({
      id: groupId,
      name: groupName,
      inviteCode,
      adminUid,
    }).catch(() => undefined);
  }, [open, groupId, groupName, inviteCode, adminUid]);

  if (!open) return null;

  const shareMessage = buildShareMessage(inviteCode);
  const whatsappUrl = `https://wa.me/?text=${encodeURIComponent(shareMessage)}`;
  const smsUrl = `sms:?&body=${encodeURIComponent(shareMessage)}`;
  const mailUrl = `mailto:?subject=${encodeURIComponent('Join my FamilyLine group')}&body=${encodeURIComponent(shareMessage)}`;
  const codeChars = inviteCode.split('');

  const handleCopy = async () => {
    try {
      await navigator.clipboard.writeText(inviteCode);
      setCopied(true);
      onCopied?.();
      window.setTimeout(() => setCopied(false), 2000);
    } catch {
      const textarea = document.createElement('textarea');
      textarea.value = inviteCode;
      document.body.appendChild(textarea);
      textarea.select();
      document.execCommand('copy');
      document.body.removeChild(textarea);
      setCopied(true);
      onCopied?.();
      window.setTimeout(() => setCopied(false), 2000);
    }
  };

  return (
    <div className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center">
      <div
        className="max-h-[90vh] w-full max-w-md overflow-y-auto rounded-2xl bg-white shadow-xl"
        role="dialog"
        aria-modal="true"
        aria-labelledby="invite-member-title"
      >
        <div className="flex items-center justify-between border-b border-navy/10 px-5 py-4">
          <h2 id="invite-member-title" className="text-lg font-bold text-brand">
            Invite Member
          </h2>
          <button
            type="button"
            onClick={onClose}
            className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/50 hover:bg-surface"
            aria-label="Close"
          >
            <X className="h-5 w-5" />
          </button>
        </div>

        <div className="bg-blue-50 px-6 py-8 text-center">
          <div className="mx-auto mb-4 flex h-16 w-16 items-center justify-center rounded-full bg-accent text-amber-950 shadow-md">
            <UserPlus className="h-8 w-8" />
          </div>
          <p className="text-sm font-medium text-navy/70">
            Growing the family circle securely.
          </p>
        </div>

        <div className="px-6 py-6">
          <p className="mb-3 text-center text-xs font-bold uppercase tracking-wider text-navy/40">
            Your Unique Family Code
          </p>
          <div className="mb-4 flex justify-center gap-2">
            {codeChars.map((char, i) => (
              <span
                key={`${char}-${i}`}
                className="flex h-12 w-10 items-center justify-center rounded-lg bg-white text-xl font-bold text-brand shadow-sm ring-1 ring-navy/10"
              >
                {char}
              </span>
            ))}
          </div>
          <div className="mb-4 flex justify-center">
            <span className="inline-flex items-center gap-2 rounded-full bg-red-50 px-4 py-1.5 text-xs font-semibold text-red-600">
              <Timer className="h-3.5 w-3.5" />
              Valid for 24 hours
            </span>
          </div>
          <p className="mb-6 text-center text-xs text-navy/50">
            Share this code so someone can join {groupName}. Codes help keep your family private
            and secure.
          </p>

          <div className="mb-6 grid grid-cols-2 gap-3">
            <a
              href={whatsappUrl}
              target="_blank"
              rel="noopener noreferrer"
              className="flex flex-col items-center gap-2 rounded-xl border border-navy/10 bg-white p-4 transition hover:bg-surface"
            >
              <span className="flex h-11 w-11 items-center justify-center rounded-full bg-emerald-100 text-emerald-600">
                <MessageCircle className="h-5 w-5" />
              </span>
              <span className="text-sm font-medium text-navy">WhatsApp</span>
            </a>
            <a
              href={smsUrl}
              className="flex flex-col items-center gap-2 rounded-xl border border-navy/10 bg-white p-4 transition hover:bg-surface"
            >
              <span className="flex h-11 w-11 items-center justify-center rounded-full bg-blue-100 text-brand">
                <Phone className="h-5 w-5" />
              </span>
              <span className="text-sm font-medium text-navy">SMS Message</span>
            </a>
            <a
              href={mailUrl}
              className="flex flex-col items-center gap-2 rounded-xl border border-navy/10 bg-white p-4 transition hover:bg-surface"
            >
              <span className="flex h-11 w-11 items-center justify-center rounded-full bg-slate-100 text-slate-600">
                <Mail className="h-5 w-5" />
              </span>
              <span className="text-sm font-medium text-navy">Email</span>
            </a>
            <button
              type="button"
              onClick={handleCopy}
              className="flex flex-col items-center gap-2 rounded-xl border border-navy/10 bg-white p-4 transition hover:bg-surface"
            >
              <span className="flex h-11 w-11 items-center justify-center rounded-full bg-amber-100 text-amber-700">
                {copied ? <Check className="h-5 w-5" /> : <Copy className="h-5 w-5" />}
              </span>
              <span className="text-sm font-medium text-navy">{copied ? 'Copied!' : 'Copy'}</span>
            </button>
          </div>

          <button type="button" onClick={onClose} className="btn-navy w-full py-4">
            Done
          </button>
        </div>
      </div>
    </div>
  );
}
