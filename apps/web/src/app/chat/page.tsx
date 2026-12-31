'use client';

import { useCallback, useEffect, useMemo, useState } from 'react';
import Link from 'next/link';
import { Archive, ArchiveRestore, MessageCirclePlus, Search, X } from 'lucide-react';
import {
  collection,
  doc,
  getDocs,
  limit,
  onSnapshot,
  orderBy,
  query,
  setDoc,
  where,
} from 'firebase/firestore';
import {
  Conversation,
  ChatMessage,
  formatRelativeTime,
  getDb,
  linkablePhoto,
  useFamilyGroups,
  useFamilyMembers,
  useRelativePhotos,
} from '@familyline/shared';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { useAuthContext } from '@/components/AuthProvider';
import { useHiddenFromMe } from '@/components/Safety';
import { Avatar } from '@/components/Avatar';

function peerUidOf(conversation: Conversation, selfUid: string) {
  return conversation.participantUids.find((uid) => uid !== selfUid) ?? '';
}

function peerNameOf(conversation: Conversation, selfUid: string) {
  const peer = peerUidOf(conversation, selfUid);
  return conversation.participantNames[peer] || 'Family member';
}

function peerPhotoOf(conversation: Conversation, selfUid: string) {
  const peer = peerUidOf(conversation, selfUid);
  return conversation.participantPhotos[peer] || '';
}

function threadHref(
  peerUid: string,
  name: string,
  photo: string,
  groupId: string
) {
  const params = new URLSearchParams({ name });
  if (linkablePhoto(photo)) params.set('photo', photo);
  if (groupId) params.set('groupId', groupId);
  return `/chat/${peerUid}?${params.toString()}`;
}

export default function ChatInboxPage() {
  const { firebaseUser, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const uid = firebaseUser?.uid ?? '';
  const { groups } = useFamilyGroups(uid || undefined, authReady);
  const [activeGroupId, setActiveGroupId] = useState('');
  const { members } = useFamilyMembers(activeGroupId || undefined);
  const relativePhotos = useRelativePhotos(groups);

  const { isBlocked, isHidden } = useHiddenFromMe();
  const [allConversations, setConversations] = useState<Conversation[]>([]);
  const conversations = useMemo(
    () => allConversations.filter((c) => !c.participantUids.some(isBlocked)),
    [allConversations, isBlocked]
  );
  const [loading, setLoading] = useState(true);
  const [searchOpen, setSearchOpen] = useState(false);
  const [searchQuery, setSearchQuery] = useState('');
  const [searching, setSearching] = useState(false);
  const [messageHits, setMessageHits] = useState<
    { conversation: Conversation; message: ChatMessage }[]
  >([]);
  const [archivedExpanded, setArchivedExpanded] = useState(false);
  const [pickerOpen, setPickerOpen] = useState(false);

  useEffect(() => {
    if (groups.length > 0 && !activeGroupId) {
      setActiveGroupId(groups[0].id);
    }
  }, [groups, activeGroupId]);

  useEffect(() => {
    if (!uid) {
      setConversations([]);
      setLoading(false);
      return;
    }

    const q = query(
      collection(getDb(), 'conversations'),
      where('participantUids', 'array-contains', uid)
    );

    const unsubscribe = onSnapshot(
      q,
      (snapshot) => {
        const list = snapshot.docs.map((snap) => {
          const data = snap.data();
          return {
            id: snap.id,
            participantUids: (data.participantUids as string[]) ?? [],
            groupId: String(data.groupId ?? ''),
            participantNames: (data.participantNames as Record<string, string>) ?? {},
            participantPhotos:
              (data.participantPhotos as Record<string, string>) ?? {},
            lastMessageText: String(data.lastMessageText ?? ''),
            lastSenderUid: String(data.lastSenderUid ?? ''),
            lastMessageAt: Number(data.lastMessageAt ?? 0),
            unreadCounts: (data.unreadCounts as Record<string, number>) ?? {},
            archivedBy: (data.archivedBy as Record<string, boolean>) ?? {},
            createdAt: Number(data.createdAt ?? 0),
          } satisfies Conversation;
        });
        list.sort((a, b) => b.lastMessageAt - a.lastMessageAt);
        setConversations(list);
        setLoading(false);
      },
      (err) => {
        console.error('[chat] inbox listener failed:', err);
        setConversations([]);
        setLoading(false);
      }
    );

    return unsubscribe;
  }, [uid]);

  const active = useMemo(
    () => conversations.filter((c) => c.archivedBy?.[uid] !== true),
    [conversations, uid]
  );
  const archived = useMemo(
    () => conversations.filter((c) => c.archivedBy?.[uid] === true),
    [conversations, uid]
  );

  const filteredActive = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q || q.length < 1) return active;
    return active.filter((c) => {
      const name = peerNameOf(c, uid).toLowerCase();
      const preview = c.lastMessageText.toLowerCase();
      return name.includes(q) || preview.includes(q);
    });
  }, [active, searchQuery, uid]);

  const filteredArchived = useMemo(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!q || q.length < 1) return archived;
    return archived.filter((c) => {
      const name = peerNameOf(c, uid).toLowerCase();
      const preview = c.lastMessageText.toLowerCase();
      return name.includes(q) || preview.includes(q);
    });
  }, [archived, searchQuery, uid]);

  useEffect(() => {
    const q = searchQuery.trim().toLowerCase();
    if (!searchOpen || q.length < 2 || conversations.length === 0) {
      setMessageHits([]);
      setSearching(false);
      return;
    }

    let cancelled = false;
    const timer = setTimeout(async () => {
      setSearching(true);
      const hits: { conversation: Conversation; message: ChatMessage }[] = [];
      try {
        for (const conversation of conversations) {
          const snap = await getDocs(
            query(
              collection(getDb(), 'conversations', conversation.id, 'messages'),
              orderBy('createdAt', 'desc'),
              limit(80)
            )
          );
          for (const docSnap of snap.docs) {
            const data = docSnap.data();
            const message = {
              id: docSnap.id,
              conversationId: conversation.id,
              senderUid: String(data.senderUid ?? ''),
              recipientUid: String(data.recipientUid ?? ''),
              type: data.type as ChatMessage['type'],
              text: String(data.text ?? ''),
              url: data.url as string | undefined,
              thumbnailUrl: data.thumbnailUrl as string | undefined,
              duration: data.duration as number | undefined,
              replyTo: data.replyTo as ChatMessage['replyTo'],
              reactions: data.reactions as ChatMessage['reactions'],
              readBy: data.readBy as string[] | undefined,
              createdAt: Number(data.createdAt ?? 0),
              read: Boolean(data.read),
            } satisfies ChatMessage;
            const haystack = `${message.text} ${messagePreview(message)}`.toLowerCase();
            if (haystack.includes(q) && !isHidden(message.id)) {
              hits.push({ conversation, message });
            }
          }
        }
        hits.sort((a, b) => b.message.createdAt - a.message.createdAt);
        if (!cancelled) setMessageHits(hits.slice(0, 40));
      } catch (err) {
        console.error('[chat] message search failed:', err);
        if (!cancelled) setMessageHits([]);
      } finally {
        if (!cancelled) setSearching(false);
      }
    }, 300);

    return () => {
      cancelled = true;
      clearTimeout(timer);
    };
  }, [searchQuery, searchOpen, conversations, isHidden]);

  const setArchived = useCallback(
    async (conversationId: string, value: boolean) => {
      if (!uid) return;
      await setDoc(
        doc(getDb(), 'conversations', conversationId),
        { archivedBy: { [uid]: value } },
        { merge: true }
      );
    },
    [uid]
  );

  const otherMembers = members.filter((m) => m.uid !== uid && !isBlocked(m.uid));

  return (
    <AuthGuard>
      <AppShell hideHeader>
        <div className="mb-4 flex items-center justify-between gap-2">
          <h1 className="text-2xl font-bold text-navy">Messages</h1>
          <div className="flex items-center gap-1">
            <button
              type="button"
              className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy hover:bg-navy/5"
              aria-label={searchOpen ? 'Close search' : 'Search'}
              onClick={() => {
                setSearchOpen((v) => !v);
                if (searchOpen) {
                  setSearchQuery('');
                  setMessageHits([]);
                }
              }}
            >
              {searchOpen ? <X className="h-5 w-5" /> : <Search className="h-5 w-5" />}
            </button>
            <button
              type="button"
              className="flex min-h-touch min-w-touch items-center justify-center rounded-full text-navy hover:bg-navy/5 disabled:opacity-40"
              aria-label="New message"
              disabled={otherMembers.length === 0}
              onClick={() => setPickerOpen(true)}
            >
              <MessageCirclePlus className="h-5 w-5" />
            </button>
          </div>
        </div>

        {groups.length > 1 && (
          <select
            value={activeGroupId}
            onChange={(e) => setActiveGroupId(e.target.value)}
            className="input-field mb-4"
            aria-label="Family group"
          >
            {groups.map((g) => (
              <option key={g.id} value={g.id}>
                {g.name}
              </option>
            ))}
          </select>
        )}

        {searchOpen && (
          <input
            autoFocus
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            placeholder="Search chats"
            className="input-field mb-4"
          />
        )}

        {loading ? (
          <p className="py-12 text-center text-navy/50">Loading…</p>
        ) : conversations.length === 0 ? (
          <div className="card text-center">
            <p className="text-navy/70">No messages yet</p>
            {otherMembers.length > 0 && (
              <button
                type="button"
                className="btn-navy mt-4"
                onClick={() => setPickerOpen(true)}
              >
                Send a message
              </button>
            )}
          </div>
        ) : (
          <div className="space-y-2">
            {filteredActive.map((conversation) => (
              <ConversationRow
                key={conversation.id}
                conversation={conversation}
                selfUid={uid}
                currentPhoto={relativePhotos[peerUidOf(conversation, uid)]}
                archived={false}
                onArchive={() => setArchived(conversation.id, true)}
              />
            ))}

            {archived.length > 0 && (
              <div className="pt-2">
                <button
                  type="button"
                  className="flex w-full items-center justify-between rounded-xl px-2 py-3 text-left hover:bg-navy/5"
                  onClick={() => setArchivedExpanded((v) => !v)}
                >
                  <span className="flex items-center gap-2 font-semibold text-navy">
                    <Archive className="h-4 w-4" />
                    Archived chats ({archived.length})
                  </span>
                  <span className="text-sm text-navy/50">
                    {archivedExpanded ? 'Hide' : 'Show'}
                  </span>
                </button>
                {archivedExpanded &&
                  filteredArchived.map((conversation) => (
                    <ConversationRow
                      key={`archived-${conversation.id}`}
                      conversation={conversation}
                      selfUid={uid}
                      currentPhoto={relativePhotos[peerUidOf(conversation, uid)]}
                      archived
                      onArchive={() => setArchived(conversation.id, false)}
                      className="mt-2"
                    />
                  ))}
              </div>
            )}

            {searchOpen && searchQuery.trim().length >= 2 && (
              <div className="pt-4">
                <p className="mb-2 text-xs font-bold uppercase tracking-wider text-brand">
                  Messages
                </p>
                {searching ? (
                  <p className="py-4 text-sm text-navy/50">Searching…</p>
                ) : messageHits.length === 0 ? (
                  <p className="py-4 text-sm text-navy/50">No message matches</p>
                ) : (
                  <div className="space-y-2">
                    {messageHits.map(({ conversation, message }) => {
                      const peer = peerUidOf(conversation, uid);
                      const name = peerNameOf(conversation, uid);
                      return (
                        <Link
                          key={`${conversation.id}-${message.id}`}
                          href={threadHref(
                            peer,
                            name,
                            peerPhotoOf(conversation, uid),
                            conversation.groupId
                          )}
                          className="card block !p-3 hover:bg-warm-cream/60"
                        >
                          <p className="font-semibold text-navy">{name}</p>
                          <p className="truncate text-sm text-navy/60">
                            {messagePreview(message)}
                          </p>
                        </Link>
                      );
                    })}
                  </div>
                )}
              </div>
            )}
          </div>
        )}

        {pickerOpen && (
          <div
            className="fixed inset-0 z-[60] flex items-end justify-center bg-navy/40 p-4 sm:items-center"
            onClick={() => setPickerOpen(false)}
          >
            <div
              className="card max-h-[70vh] w-full max-w-lg overflow-y-auto"
              onClick={(e) => e.stopPropagation()}
            >
              <div className="mb-4 flex items-center justify-between">
                <h2 className="text-lg font-bold text-navy">Who do you want to message?</h2>
                <button
                  type="button"
                  className="text-navy/50 hover:text-navy"
                  onClick={() => setPickerOpen(false)}
                  aria-label="Close"
                >
                  <X className="h-5 w-5" />
                </button>
              </div>
              {otherMembers.length === 0 ? (
                <p className="text-navy/60">No one else has joined your family yet.</p>
              ) : (
                <ul className="space-y-1">
                  {otherMembers.map((member) => (
                    <li key={member.uid}>
                      <Link
                        href={threadHref(
                          member.uid,
                          member.displayName,
                          member.photoURL ?? '',
                          activeGroupId
                        )}
                        className="flex items-center gap-3 rounded-xl px-2 py-3 hover:bg-warm-cream/80"
                        onClick={() => setPickerOpen(false)}
                      >
                        <Avatar
                          name={member.displayName}
                          photoURL={member.photoURL}
                          size="md"
                        />
                        <span className="font-medium text-navy">
                          {member.displayName}
                        </span>
                      </Link>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </div>
        )}
      </AppShell>
    </AuthGuard>
  );
}

function messagePreview(message: Pick<ChatMessage, 'type' | 'text'>) {
  if (message.type === 'voice') return '🎤 Voice message';
  if (message.type === 'photo') return '📷 Photo';
  if (message.type === 'video') return '🎬 Video';
  return message.text.trim() || 'Message';
}

function ConversationRow({
  conversation,
  selfUid,
  currentPhoto,
  archived,
  onArchive,
  className = '',
}: {
  conversation: Conversation;
  selfUid: string;
  /** Empty when they are in none of this person's families. */
  currentPhoto?: string;
  archived: boolean;
  onArchive: () => void;
  className?: string;
}) {
  const peer = peerUidOf(conversation, selfUid);
  const name = peerNameOf(conversation, selfUid);
  const photo = currentPhoto || peerPhotoOf(conversation, selfUid);
  const unread = conversation.unreadCounts?.[selfUid] ?? 0;

  return (
    <div
      className={`card flex items-center gap-3 !p-3 ${className}`}
    >
      <Link
        href={threadHref(peer, name, photo, conversation.groupId)}
        className="flex min-w-0 flex-1 items-center gap-3"
      >
        <Avatar name={name} photoURL={photo || undefined} size="md" />
        <div className="min-w-0 flex-1">
          <div className="flex items-center justify-between gap-2">
            <p className="truncate font-semibold text-navy">{name}</p>
            {conversation.lastMessageAt > 0 && (
              <span className="shrink-0 text-xs text-navy/45">
                {formatRelativeTime(conversation.lastMessageAt)}
              </span>
            )}
          </div>
          <p className="truncate text-sm text-navy/60">
            {conversation.lastMessageText || 'No messages yet'}
          </p>
        </div>
        {unread > 0 && (
          <span className="flex h-6 min-w-6 items-center justify-center rounded-full bg-accent px-1.5 text-xs font-bold text-amber-950">
            {unread > 99 ? '99+' : unread}
          </span>
        )}
      </Link>
      <button
        type="button"
        className="flex min-h-touch min-w-touch shrink-0 items-center justify-center rounded-full text-navy/50 hover:bg-navy/5 hover:text-navy"
        aria-label={archived ? 'Unarchive' : 'Archive'}
        title={archived ? 'Unarchive' : 'Archive'}
        onClick={(e) => {
          e.preventDefault();
          onArchive();
        }}
      >
        {archived ? (
          <ArchiveRestore className="h-4 w-4" />
        ) : (
          <Archive className="h-4 w-4" />
        )}
      </button>
    </div>
  );
}
