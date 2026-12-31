'use client';

import { ChangeEvent, FormEvent, Suspense, useCallback, useEffect, useRef, useState } from 'react';
import Link from 'next/link';
import { useParams, useSearchParams } from 'next/navigation';
import {
  ArrowLeft,
  Camera,
  Flag,
  Image as ImageIcon,
  Mic,
  Paperclip,
  Reply,
  Send,
  Square,
  SmilePlus,
  Video,
  X,
} from 'lucide-react';
import {
  arrayUnion,
  collection,
  doc,
  getDoc,
  increment,
  onSnapshot,
  orderBy,
  query,
  setDoc,
  updateDoc,
  writeBatch,
} from 'firebase/firestore';
import {
  CHAT_REACTION_EMOJIS,
  ChatMessage,
  ChatMessageType,
  ChatReplyTo,
  conversationIdFor,
  describeMediaFile,
  formatDuration,
  formatRelativeTime,
  getDb,
  linkablePhoto,
  MAX_CHAT_MESSAGE_LENGTH,
  MAX_CHAT_VOICE_SECONDS,
  pickRecorderMimeType,
  uploadMedia,
  useFamilyGroups,
  useFamilyMembers,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { Avatar } from '@/components/Avatar';
import { SafetyMenu, useHiddenFromMe, useSafetyActions } from '@/components/Safety';
import { refuseOffensiveText } from '@/lib/contentFilter';
import { friendlyError } from '@/lib/friendlyError';

function previewForType(type: ChatMessageType, text: string) {
  if (type === 'voice') return '🎤 Voice message';
  if (type === 'photo') return '📷 Photo';
  if (type === 'video') return '🎬 Video';
  return text.trim() || 'Message';
}

export default function ChatThreadPage() {
  return (
    <Suspense
      fallback={
        <AuthGuard>
          <AppShell hideHeader>
            <p className="py-12 text-center text-navy/50">Loading…</p>
          </AppShell>
        </AuthGuard>
      }
    >
      <ChatThreadInner />
    </Suspense>
  );
}

function ChatThreadInner() {
  const params = useParams();
  const searchParams = useSearchParams();
  const peerUid = params.peerUid as string;
  const peerNameParam = searchParams.get('name')?.trim() || '';
  const peerPhotoParam = searchParams.get('photo')?.trim() || '';
  const groupIdParam = searchParams.get('groupId')?.trim() || '';

  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const uid = firebaseUser?.uid ?? '';
  const { groups } = useFamilyGroups(uid || undefined, authReady);
  const [activeGroupId, setActiveGroupId] = useState(groupIdParam);
  const { members } = useFamilyMembers(activeGroupId || undefined);

  const conversationId = uid && peerUid ? conversationIdFor(uid, peerUid) : '';
  const { isBlocked, isHidden } = useHiddenFromMe();
  const [messages, setMessages] = useState<ChatMessage[]>([]);
  const visibleMessages = messages.filter((m) => !isHidden(m.id));
  const [loading, setLoading] = useState(true);
  const [text, setText] = useState('');
  const [sending, setSending] = useState(false);
  const [sendError, setSendError] = useState('');
  const [replyTo, setReplyTo] = useState<ChatReplyTo | null>(null);
  const [reactionFor, setReactionFor] = useState<string | null>(null);
  const [fullscreenUrl, setFullscreenUrl] = useState<string | null>(null);
  const [recording, setRecording] = useState(false);
  const [attachOpen, setAttachOpen] = useState(false);
  const [recordSeconds, setRecordSeconds] = useState(0);

  const bottomRef = useRef<HTMLDivElement>(null);
  const fileInputRef = useRef<HTMLInputElement>(null);
  const discardRecordingRef = useRef(false);

  const openAttach = (accept: string, capture?: 'user') => {
    const input = fileInputRef.current;
    if (!input) return;
    input.accept = accept;
    if (capture) input.setAttribute('capture', capture);
    else input.removeAttribute('capture');
    setAttachOpen(false);
    input.click();
  };
  const mediaRecorderRef = useRef<MediaRecorder | null>(null);
  const chunksRef = useRef<Blob[]>([]);
  const streamRef = useRef<MediaStream | null>(null);
  const timerRef = useRef<ReturnType<typeof setInterval> | null>(null);
  const recordSecondsRef = useRef(0);
  const markedReadRef = useRef<Set<string>>(new Set());

  const peerMember = members.find((m) => m.uid === peerUid);
  const peerName = peerNameParam || peerMember?.displayName || 'Family member';
  const peerPhoto = peerMember?.photoURL || peerPhotoParam;

  useEffect(() => {
    if (groupIdParam) {
      setActiveGroupId(groupIdParam);
      return;
    }
    if (groups.length > 0 && !activeGroupId) {
      setActiveGroupId(groups[0].id);
    }
  }, [groupIdParam, groups, activeGroupId]);

  useEffect(() => {
    if (!conversationId) {
      setMessages([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'conversations', conversationId, 'messages'),
      orderBy('createdAt', 'asc')
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const list = snapshot.docs.map((snap) => {
          const data = snap.data();
          return {
            id: snap.id,
            conversationId,
            senderUid: String(data.senderUid ?? ''),
            recipientUid: String(data.recipientUid ?? ''),
            type: (data.type as ChatMessageType) ?? 'text',
            text: String(data.text ?? ''),
            url: data.url as string | undefined,
            thumbnailUrl: data.thumbnailUrl as string | undefined,
            duration: data.duration as number | undefined,
            replyTo: (data.replyTo as ChatReplyTo | null | undefined) ?? null,
            reactions: (data.reactions as Record<string, string[]>) ?? {},
            readBy: (data.readBy as string[]) ?? [],
            createdAt: Number(data.createdAt ?? 0),
            read: Boolean(data.read),
          } satisfies ChatMessage;
        });
        setMessages(list);
        setLoading(false);
      },
      (err) => {
        console.error('[chat] messages listener failed:', err);
        setMessages([]);
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [conversationId]);

  useEffect(() => {
    bottomRef.current?.scrollIntoView({ behavior: 'smooth' });
  }, [messages.length]);

  const markRead = useCallback(async () => {
    if (!uid || !conversationId) return;
    const unread = messages.filter(
      (m) => m.recipientUid === uid && !m.read && !markedReadRef.current.has(m.id)
    );
    if (unread.length === 0) {
      try {
        const convSnap = await getDoc(doc(getDb(), 'conversations', conversationId));
        if (convSnap.exists()) {
          const counts = (convSnap.data().unreadCounts as Record<string, number>) ?? {};
          if ((counts[uid] ?? 0) > 0) {
            await updateDoc(doc(getDb(), 'conversations', conversationId), {
              [`unreadCounts.${uid}`]: 0,
            });
          }
        }
      } catch {
        /* ignore */
      }
      return;
    }

    unread.forEach((m) => markedReadRef.current.add(m.id));
    try {
      const batch = writeBatch(getDb());
      for (const message of unread.slice(0, 400)) {
        batch.update(doc(getDb(), 'conversations', conversationId, 'messages', message.id), {
          read: true,
          readBy: arrayUnion(uid),
        });
      }
      batch.update(doc(getDb(), 'conversations', conversationId), {
        [`unreadCounts.${uid}`]: 0,
      });
      await batch.commit();
    } catch (err) {
      unread.forEach((m) => markedReadRef.current.delete(m.id));
      console.error('[chat] mark read failed:', err);
    }
  }, [uid, conversationId, messages]);

  useEffect(() => {
    if (messages.length > 0) void markRead();
  }, [messages, markRead]);

  const ensureConversation = async () => {
    if (!uid || !peerUid || !conversationId) {
      throw new Error('Not signed in');
    }
    const groupId = activeGroupId || groupIdParam;
    if (!groupId) {
      throw new Error('Pick a family group before messaging.');
    }

    const convRef = doc(getDb(), 'conversations', conversationId);
    const existing = await getDoc(convRef);
    if (existing.exists()) return { convRef, groupId, created: false };

    const now = Date.now();
    const senderName = userProfile?.displayName ?? 'You';
    const senderPhoto = linkablePhoto(userProfile?.photoURL);
    await setDoc(convRef, {
      participantUids: [uid, peerUid].sort(),
      groupId,
      participantNames: {
        [uid]: senderName,
        [peerUid]: peerName,
      },
      participantPhotos: {
        [uid]: senderPhoto,
        [peerUid]: linkablePhoto(peerPhoto),
      },
      lastMessageText: '',
      lastSenderUid: uid,
      lastMessageAt: 0,
      unreadCounts: { [uid]: 0, [peerUid]: 0 },
      archivedBy: { [uid]: false, [peerUid]: false },
      createdAt: now,
    });
    return { convRef, groupId, created: true };
  };

  const sendMessage = async (input: {
    type: ChatMessageType;
    text?: string;
    url?: string;
    thumbnailUrl?: string;
    duration?: number;
    messageId?: string;
  }) => {
    if (!uid || !peerUid || !conversationId) return;
    const trimmed = (input.text ?? '').trim();
    if (input.type === 'text' && !trimmed) return;
    if (input.type !== 'text' && !input.url) {
      throw new Error('Media upload failed. Please try again.');
    }
    if (trimmed.length > MAX_CHAT_MESSAGE_LENGTH) {
      throw new Error(`Messages can be at most ${MAX_CHAT_MESSAGE_LENGTH} characters.`);
    }

    refuseOffensiveText(trimmed);

    setSending(true);
    try {
      const { convRef } = await ensureConversation();
      const now = Date.now();
      const messageRef = input.messageId
        ? doc(getDb(), 'conversations', conversationId, 'messages', input.messageId)
        : doc(collection(getDb(), 'conversations', conversationId, 'messages'));

      const payload: Record<string, unknown> = {
        senderUid: uid,
        recipientUid: peerUid,
        type: input.type,
        text: trimmed,
        createdAt: now,
        read: false,
        reactions: {},
        readBy: [],
      };
      if (input.url) payload.url = input.url;
      if (input.thumbnailUrl) payload.thumbnailUrl = input.thumbnailUrl;
      if (input.duration && input.duration > 0) payload.duration = input.duration;
      if (replyTo?.messageId) payload.replyTo = replyTo;

      const preview = previewForType(input.type, trimmed);
      const senderName = userProfile?.displayName ?? 'You';
      const senderPhoto = linkablePhoto(userProfile?.photoURL);

      const batch = writeBatch(getDb());
      batch.set(messageRef, payload);
      batch.set(
        convRef,
        {
          participantNames: { [uid]: senderName, [peerUid]: peerName },
          participantPhotos: { [uid]: senderPhoto, [peerUid]: linkablePhoto(peerPhoto) },
          lastMessageText: preview,
          lastSenderUid: uid,
          lastMessageAt: now,
          unreadCounts: { [peerUid]: increment(1), [uid]: 0 },
          archivedBy: { [uid]: false },
        },
        { merge: true }
      );
      await batch.commit();

      setText('');
      setReplyTo(null);
    } finally {
      setSending(false);
    }
  };

  const handleSendText = async (e?: FormEvent) => {
    e?.preventDefault();
    if (!text.trim() || sending) return;
    setSendError('');
    try {
      await sendMessage({ type: 'text', text });
    } catch (err) {
      setSendError(friendlyError(err, 'That didn’t send. Please try again.'));
    }
  };

  const handleAttach = async (e: ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = '';
    if (!file || !conversationId) return;
    setSendError('');

    const media = describeMediaFile(file);
    if (!media) {
      setSendError('Please choose a photo or a video.');
      return;
    }

    setSending(true);
    try {
      await ensureConversation();
      const messageId = doc(collection(getDb(), 'conversations', conversationId, 'messages')).id;
      const url = await uploadMedia(
        `chats/${conversationId}/media/${messageId}`,
        file,
        media.contentType
      );
      await sendMessage({
        type: media.kind,
        text: '',
        url,
        thumbnailUrl: media.kind === 'photo' ? url : undefined,
        messageId,
      });
    } catch (err) {
      setSendError(friendlyError(err, 'That didn’t send. Please try again.'));
      setSending(false);
    }
  };

  const cancelRecording = () => {
    discardRecordingRef.current = true;
    stopRecording();
  };

  const stopRecording = () => {
    mediaRecorderRef.current?.stop();
    if (timerRef.current) {
      clearInterval(timerRef.current);
      timerRef.current = null;
    }
    setRecording(false);
  };

  const startRecording = async () => {
    if (recording || sending) return;
    setSendError('');
    discardRecordingRef.current = false;
    try {
      const stream = await navigator.mediaDevices.getUserMedia({ audio: true });
      streamRef.current = stream;
      const recorder = new MediaRecorder(stream, { mimeType: pickRecorderMimeType('voice') });
      chunksRef.current = [];
      recorder.ondataavailable = (ev) => {
        if (ev.data.size > 0) chunksRef.current.push(ev.data);
      };
      recorder.onstop = async () => {
        stream.getTracks().forEach((t) => t.stop());
        streamRef.current = null;
        const blobType = recorder.mimeType || 'audio/webm';
        const blob = new Blob(chunksRef.current, { type: blobType });
        const seconds = recordSecondsRef.current;
        recordSecondsRef.current = 0;
        setRecordSeconds(0);
        if (discardRecordingRef.current || blob.size === 0 || !conversationId) return;

        setSending(true);
        try {
          await ensureConversation();
          const messageId = doc(
            collection(getDb(), 'conversations', conversationId, 'messages')
          ).id;
          const url = await uploadMedia(
            `chats/${conversationId}/voice/${messageId}`,
            blob,
            blobType
          );
          await sendMessage({
            type: 'voice',
            text: '',
            url,
            duration: Math.max(1, seconds),
            messageId,
          });
        } catch (err) {
          setSendError(friendlyError(err, 'That didn’t send. Please try again.'));
          setSending(false);
        }
      };
      recorder.start(100);
      mediaRecorderRef.current = recorder;
      setRecording(true);
      recordSecondsRef.current = 0;
      setRecordSeconds(0);
      timerRef.current = setInterval(() => {
        setRecordSeconds((s) => {
          const next = s + 1;
          recordSecondsRef.current = next;
          if (next >= MAX_CHAT_VOICE_SECONDS) {
            stopRecording();
            return MAX_CHAT_VOICE_SECONDS;
          }
          return next;
        });
      }, 1000);
    } catch {
      setSendError('We can’t use your microphone. Allow it for this website, then try again.');
    }
  };

  const toggleReaction = async (messageId: string, emoji: string) => {
    if (!uid || !conversationId) return;
    const message = messages.find((m) => m.id === messageId);
    if (!message) return;

    const reactions = { ...(message.reactions ?? {}) };
    const list = [...(reactions[emoji] ?? [])];
    const idx = list.indexOf(uid);
    if (idx >= 0) list.splice(idx, 1);
    else list.push(uid);
    if (list.length === 0) delete reactions[emoji];
    else reactions[emoji] = list;

    try {
      await updateDoc(doc(getDb(), 'conversations', conversationId, 'messages', messageId), {
        reactions,
      });
    } catch (err) {
      console.error('[chat] reaction failed:', err);
    }
    setReactionFor(null);
  };

  return (
    <AuthGuard>
      <AppShell hideHeader>
        <div className="-mx-4 -mt-4 flex min-h-[calc(100vh-6.5rem)] flex-col">
          <header className="sticky top-0 z-30 flex items-center gap-3 border-b border-navy/10 bg-white/95 px-3 py-2 backdrop-blur-sm">
            <Link
              href="/chat"
              className="flex min-h-touch min-w-touch items-center justify-center text-navy"
              aria-label="Back to messages"
            >
              <ArrowLeft className="h-5 w-5" />
            </Link>
            <Avatar name={peerName} photoURL={peerPhoto || undefined} size="sm" />
            <div className="min-w-0 flex-1">
              <p className="truncate font-semibold text-navy">{peerName}</p>
            </div>
            <SafetyMenu
              target={{
                targetType: 'person',
                targetId: peerUid,
                reportedUid: peerUid,
                reportedName: peerName,
                groupId: activeGroupId,
              }}
            />
          </header>

          <div className="flex-1 space-y-2 overflow-y-auto px-3 py-3">
            {loading ? (
              <p className="py-12 text-center text-navy/50">Loading…</p>
            ) : visibleMessages.length === 0 ? (
              <p className="py-12 text-center text-navy/50">Say hello to {peerName}.</p>
            ) : (
              visibleMessages.map((message) => {
                const mine = message.senderUid === uid;
                return (
                  <MessageBubble
                    key={message.id}
                    message={message}
                    mine={mine}
                    selfUid={uid}
                    reactionOpen={reactionFor === message.id}
                    onToggleReactionPanel={() =>
                      setReactionFor((id) => (id === message.id ? null : message.id))
                    }
                    onReact={(emoji) => toggleReaction(message.id, emoji)}
                    onReply={() =>
                      setReplyTo({
                        messageId: message.id,
                        senderName: mine ? (userProfile?.displayName ?? 'You') : peerName,
                        preview: previewForType(message.type, message.text),
                      })
                    }
                    onOpenPhoto={(url) => setFullscreenUrl(url)}
                    peerName={peerName}
                    groupId={activeGroupId}
                  />
                );
              })
            )}
            <div ref={bottomRef} />
          </div>

          {replyTo && (
            <div className="mx-3 mb-2 flex items-start gap-2 rounded-xl border border-navy/10 bg-white px-3 py-2">
              <Reply className="mt-0.5 h-4 w-4 shrink-0 text-brand" />
              <div className="min-w-0 flex-1">
                <p className="text-xs font-semibold text-brand">{replyTo.senderName}</p>
                <p className="truncate text-sm text-navy/70">{replyTo.preview}</p>
              </div>
              <button
                type="button"
                className="text-navy/40 hover:text-navy"
                aria-label="Cancel reply"
                onClick={() => setReplyTo(null)}
              >
                <X className="h-4 w-4" />
              </button>
            </div>
          )}

          {sendError && !isBlocked(peerUid) && (
            <p
              className="mx-3 mb-2 rounded-xl bg-red-50 px-4 py-3 text-sm text-red-700"
              role="alert"
            >
              {sendError}
            </p>
          )}

          {isBlocked(peerUid) ? (
            <BlockedBar uid={peerUid} name={peerName} />
          ) : (
            <form
              onSubmit={handleSendText}
              className="sticky bottom-0 border-t border-navy/10 bg-white/95 px-3 py-2 backdrop-blur-sm safe-area-bottom"
            >
              {recording ? (
                <div className="flex items-center gap-3 py-1">
                  <span className="h-2.5 w-2.5 animate-pulse rounded-full bg-red-500" />
                  <span className="flex-1 font-medium text-navy">
                    Recording {formatDuration(recordSeconds)}
                  </span>
                  <button
                    type="button"
                    className="min-h-touch px-3 font-semibold text-navy/70 hover:text-navy"
                    onClick={cancelRecording}
                  >
                    Cancel
                  </button>
                  <button type="button" className="btn-navy !px-4" onClick={stopRecording}>
                    <Send className="h-4 w-4" />
                    Send
                  </button>
                </div>
              ) : (
                <div className="relative flex items-end gap-2">
                  <input
                    ref={fileInputRef}
                    type="file"
                    accept="image/*,video/*"
                    className="hidden"
                    onChange={handleAttach}
                  />
                  {attachOpen && (
                    <div className="absolute bottom-16 left-3 z-10 w-52 rounded-xl bg-white p-1 shadow-lg ring-1 ring-navy/10">
                      <button
                        type="button"
                        className="flex w-full items-center gap-2 rounded-lg px-3 min-h-touch text-left hover:bg-navy/5"
                        onClick={() => openAttach('image/*', 'user')}
                      >
                        <Camera className="h-4 w-4" /> Take a photo
                      </button>
                      <button
                        type="button"
                        className="flex w-full items-center gap-2 rounded-lg px-3 min-h-touch text-left hover:bg-navy/5"
                        onClick={() => openAttach('image/*')}
                      >
                        <ImageIcon className="h-4 w-4" /> Choose a photo
                      </button>
                      <button
                        type="button"
                        className="flex w-full items-center gap-2 rounded-lg px-3 min-h-touch text-left hover:bg-navy/5"
                        onClick={() => openAttach('video/*', 'user')}
                      >
                        <Video className="h-4 w-4" /> Record a video
                      </button>
                      <button
                        type="button"
                        className="flex w-full items-center gap-2 rounded-lg px-3 min-h-touch text-left hover:bg-navy/5"
                        onClick={() => openAttach('video/*')}
                      >
                        <Video className="h-4 w-4" /> Choose a video
                      </button>
                    </div>
                  )}
                  <button
                    type="button"
                    className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/60 hover:bg-navy/5 hover:text-navy disabled:opacity-40"
                    aria-label="Send a photo or video"
                    disabled={sending}
                    onClick={() => setAttachOpen((open) => !open)}
                  >
                    <Paperclip className="h-5 w-5" />
                  </button>
                  <input
                    value={text}
                    onChange={(e) => setText(e.target.value.slice(0, MAX_CHAT_MESSAGE_LENGTH))}
                    placeholder="Message"
                    className="input-field !min-h-11 flex-1 !rounded-2xl !py-2.5"
                    disabled={sending}
                  />
                  {text.trim() ? (
                    <button
                      type="submit"
                      className="flex min-h-touch min-w-touch items-center justify-center rounded-full bg-brand text-white disabled:opacity-40"
                      disabled={sending}
                      aria-label="Send"
                    >
                      <Send className="h-5 w-5" />
                    </button>
                  ) : (
                    <button
                      type="button"
                      className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy/60 hover:bg-navy/5 hover:text-navy disabled:opacity-40"
                      aria-label="Record voice message"
                      disabled={sending}
                      onClick={startRecording}
                    >
                      <Mic className="h-5 w-5" />
                    </button>
                  )}
                </div>
              )}
            </form>
          )}
        </div>

        {fullscreenUrl && (
          <div
            className="fixed inset-0 z-[70] flex items-center justify-center bg-navy/90 p-4"
            onClick={() => setFullscreenUrl(null)}
          >
            <button
              type="button"
              className="absolute right-4 top-4 text-white"
              aria-label="Close"
              onClick={() => setFullscreenUrl(null)}
            >
              <X className="h-7 w-7" />
            </button>
            {/* eslint-disable-next-line @next/next/no-img-element */}
            <img
              src={fullscreenUrl}
              alt=""
              className="max-h-full max-w-full object-contain"
              onClick={(e) => e.stopPropagation()}
            />
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}

function BlockedBar({ uid, name }: { uid: string; name: string }) {
  const { unblock } = useSafetyActions();
  return (
    <div className="sticky bottom-0 flex items-center gap-3 border-t border-navy/10 bg-white px-4 py-3">
      <p className="flex-1 text-navy/70">You blocked {name}.</p>
      <button type="button" className="btn-secondary !px-5" onClick={() => void unblock(uid, name)}>
        Unblock
      </button>
    </div>
  );
}

function MessageBubble({
  message,
  mine,
  selfUid,
  reactionOpen,
  onToggleReactionPanel,
  onReact,
  onReply,
  onOpenPhoto,
  peerName,
  groupId,
}: {
  message: ChatMessage;
  mine: boolean;
  selfUid: string;
  reactionOpen: boolean;
  onToggleReactionPanel: () => void;
  onReact: (emoji: string) => void;
  onReply: () => void;
  onOpenPhoto: (url: string) => void;
  peerName: string;
  groupId: string;
}) {
  const { report } = useSafetyActions();
  const longPressTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const reactionEntries = Object.entries(message.reactions ?? {}).filter(
    ([, uids]) => uids.length > 0
  );

  const clearLongPress = () => {
    if (longPressTimer.current) {
      clearTimeout(longPressTimer.current);
      longPressTimer.current = null;
    }
  };

  return (
    <div className={`flex ${mine ? 'justify-end' : 'justify-start'}`}>
      <div
        className="group relative max-w-[85%]"
        onContextMenu={(e) => {
          e.preventDefault();
          onToggleReactionPanel();
        }}
        onPointerDown={() => {
          longPressTimer.current = setTimeout(() => onToggleReactionPanel(), 500);
        }}
        onPointerUp={clearLongPress}
        onPointerLeave={clearLongPress}
        onPointerCancel={clearLongPress}
      >
        <div
          className={`rounded-2xl px-3 py-2 shadow-sm ${
            mine ? 'rounded-br-md bg-brand text-white' : 'rounded-bl-md bg-white text-navy'
          }`}
        >
          {message.replyTo?.messageId && (
            <div
              className={`mb-1.5 rounded-lg border-l-2 px-2 py-1 text-xs ${
                mine
                  ? 'border-white/50 bg-white/15 text-white/90'
                  : 'border-brand/40 bg-navy/5 text-navy/70'
              }`}
            >
              <p className="font-semibold">{message.replyTo.senderName}</p>
              <p className="truncate">{message.replyTo.preview}</p>
            </div>
          )}

          {message.type === 'text' && (
            <p className="whitespace-pre-wrap break-words text-[15px] leading-snug">
              {message.text}
            </p>
          )}

          {message.type === 'voice' && message.url && (
            <VoicePlayer url={message.url} duration={message.duration} mine={mine} />
          )}

          {message.type === 'photo' && message.url && (
            <button
              type="button"
              className="block overflow-hidden rounded-xl"
              onClick={() => onOpenPhoto(message.url!)}
            >
              {/* eslint-disable-next-line @next/next/no-img-element */}
              <img
                src={message.thumbnailUrl || message.url}
                alt=""
                className="max-h-64 max-w-full object-cover"
              />
            </button>
          )}

          {message.type === 'video' && message.url && (
            <video
              src={message.url}
              controls
              className="max-h-64 max-w-full rounded-xl"
              preload="metadata"
            />
          )}

          <p className={`mt-1 text-[10px] ${mine ? 'text-white/70' : 'text-navy/40'}`}>
            {formatRelativeTime(message.createdAt)}
            {mine && message.read ? ' · Read' : ''}
          </p>
        </div>

        {reactionEntries.length > 0 && (
          <div className={`mt-1 flex flex-wrap gap-1 ${mine ? 'justify-end' : 'justify-start'}`}>
            {reactionEntries.map(([emoji, uids]) => (
              <button
                key={emoji}
                type="button"
                className={`rounded-full border px-1.5 py-0.5 text-xs ${
                  uids.includes(selfUid) ? 'border-brand/40 bg-brand/10' : 'border-navy/10 bg-white'
                }`}
                onClick={() => onReact(emoji)}
              >
                {emoji} {uids.length}
              </button>
            ))}
          </div>
        )}

        <div
          className={`mt-1 flex gap-1 opacity-0 transition-opacity focus-within:opacity-100 group-hover:opacity-100 [@media(hover:none)]:opacity-100 ${
            mine ? 'justify-end' : 'justify-start'
          } ${reactionOpen ? 'opacity-100' : ''}`}
        >
          <button
            type="button"
            className="flex items-center gap-1 rounded-full bg-white px-3 py-1.5 text-xs font-semibold text-navy/70 shadow-sm hover:text-navy"
            onClick={onReply}
          >
            <Reply className="h-4 w-4" />
            Reply
          </button>
          <button
            type="button"
            className="flex items-center gap-1 rounded-full bg-white px-3 py-1.5 text-xs font-semibold text-navy/70 shadow-sm hover:text-navy"
            onClick={onToggleReactionPanel}
          >
            <SmilePlus className="h-4 w-4" />
            React
          </button>
          {!mine && (
            <button
              type="button"
              className="flex items-center gap-1 rounded-full bg-white px-3 py-1.5 text-xs font-semibold text-navy/70 shadow-sm hover:text-navy"
              onClick={() =>
                report({
                  targetType: 'message',
                  targetId: message.id,
                  reportedUid: message.senderUid,
                  reportedName: peerName,
                  groupId,
                  text: message.text,
                  mediaUrl: message.url,
                  mediaType: message.url && message.type !== 'text' ? message.type : '',
                })
              }
            >
              <Flag className="h-4 w-4" />
              Report
            </button>
          )}
        </div>

        {reactionOpen && (
          <div
            className={`absolute z-20 mt-1 flex gap-1 rounded-full border border-navy/10 bg-white p-1.5 shadow-lg ${
              mine ? 'right-0' : 'left-0'
            }`}
          >
            {CHAT_REACTION_EMOJIS.map((emoji) => (
              <button
                key={emoji}
                type="button"
                className="rounded-full px-1.5 py-0.5 text-lg hover:bg-warm-cream"
                onClick={() => onReact(emoji)}
              >
                {emoji}
              </button>
            ))}
          </div>
        )}
      </div>
    </div>
  );
}

function VoicePlayer({ url, duration, mine }: { url: string; duration?: number; mine: boolean }) {
  const audioRef = useRef<HTMLAudioElement>(null);
  const [playing, setPlaying] = useState(false);
  const [progress, setProgress] = useState(0);

  useEffect(() => {
    const audio = audioRef.current;
    if (!audio) return;
    const onTime = () => {
      if (!audio.duration) return;
      setProgress(audio.currentTime / audio.duration);
    };
    const onEnded = () => {
      setPlaying(false);
      setProgress(0);
    };
    audio.addEventListener('timeupdate', onTime);
    audio.addEventListener('ended', onEnded);
    return () => {
      audio.removeEventListener('timeupdate', onTime);
      audio.removeEventListener('ended', onEnded);
    };
  }, []);

  return (
    <div className="flex min-w-[180px] items-center gap-2 py-1">
      <audio ref={audioRef} src={url} preload="metadata" />
      <button
        type="button"
        className={`flex h-9 w-9 items-center justify-center rounded-full ${
          mine ? 'bg-white/20 text-white' : 'bg-brand/10 text-brand'
        }`}
        aria-label={playing ? 'Pause' : 'Play'}
        onClick={() => {
          const audio = audioRef.current;
          if (!audio) return;
          if (playing) {
            audio.pause();
            setPlaying(false);
          } else {
            void audio.play();
            setPlaying(true);
          }
        }}
      >
        {playing ? <Square className="h-3.5 w-3.5" /> : <Mic className="h-4 w-4" />}
      </button>
      <div className="flex-1">
        <div
          className={`h-1.5 overflow-hidden rounded-full ${mine ? 'bg-white/25' : 'bg-navy/10'}`}
        >
          <div
            className={`h-full rounded-full ${mine ? 'bg-white' : 'bg-brand'}`}
            style={{ width: `${Math.round(progress * 100)}%` }}
          />
        </div>
        {duration != null && duration > 0 && (
          <p className={`mt-1 text-[10px] ${mine ? 'text-white/70' : 'text-navy/45'}`}>
            {formatDuration(duration)}
          </p>
        )}
      </div>
    </div>
  );
}
