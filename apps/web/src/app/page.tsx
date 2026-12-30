'use client';

import { useState, useEffect, useCallback, useMemo } from 'react';
import Link from 'next/link';
import { Phone, Link2 } from 'lucide-react';
import {
  useFamilyGroups,
  useFamilyMembers,
  useWebRTC,
  useIncomingConnectRequests,
  useMinorJoinRequests,
  createConnectRequest,
  getDb,
  FamilyMember,
  generateInviteCode,
  familyMemberDocId,
  Relationship,
  CallType,
  isUserMinor,
  getMinorAgeThreshold,
  submitMinorJoinRequest,
  addUserToFamilyGroup,
  registerCallParticipants,
  ringPhones,
  endCallSession,
  quickReplyFrom,
  readCallReply,
  updateCallSession,
  CALL_RING_TIMEOUT_MS,
  findGroupByInviteCode,
} from '@familyline/shared';
import { collection, doc, setDoc, writeBatch, getDoc, onSnapshot } from 'firebase/firestore';
import { AppShell } from '@/components/AppShell';
import { AuthGuard } from '@/components/AuthGuard';
import { GroupSwitcher } from '@/components/GroupSwitcher';
import { DoorbellCard } from '@/components/DoorbellCard';
import { ContactList } from '@/components/ContactList';
import { CallOverlay } from '@/components/CallOverlay';
import { ConnectFamiliesModal } from '@/components/ConnectFamiliesModal';
import { ConnectRequestsInbox } from '@/components/ConnectRequestsInbox';
import { ConnectedGroupsSection } from '@/components/ConnectedGroupsSection';
import { CreateGroupModal } from '@/components/CreateGroupModal';
import { JoinGroupModal } from '@/components/JoinGroupModal';
import { InviteMemberModal } from '@/components/InviteMemberModal';
import { FamilyCallQueue } from '@/components/FamilyCallQueue';
import { FamilyCallPreflightModal } from '@/components/FamilyCallPreflightModal';
import { MinorJoinPendingBanner } from '@/components/MinorJoinPendingBanner';
import { useHiddenFromMe } from '@/components/Safety';
import { Toast } from '@/components/Toast';
import { useAuthContext } from '@/components/AuthProvider';
import { refuseOffensiveText } from '@/lib/contentFilter';
import { friendlyError } from '@/lib/friendlyError';

export default function DashboardPage() {
  const { firebaseUser, userProfile, loading: authLoading } = useAuthContext();
  const authReady = !authLoading && !!firebaseUser;
  const {
    groups,
    loading: groupsLoading,
    error: groupsError,
  } = useFamilyGroups(firebaseUser?.uid, authReady);
  const [activeGroupId, setActiveGroupId] = useState('');
  const { members: everyone, loading: membersLoading } = useFamilyMembers(activeGroupId);
  const { isBlocked } = useHiddenFromMe();
  const members = useMemo(() => everyone.filter((m) => !isBlocked(m.uid)), [everyone, isBlocked]);
  const [newGroupName, setNewGroupName] = useState('');
  const [creatingGroup, setCreatingGroup] = useState(false);
  const [joiningGroup, setJoiningGroup] = useState(false);
  const [groupActionError, setGroupActionError] = useState('');
  const [activeCall, setActiveCall] = useState<{
    callId: string;
    type: 'voice' | 'video';
    participantName: string;
    participantPhotoURL?: string;
    isInitiator: boolean;
  } | null>(null);
  const [showConnectModal, setShowConnectModal] = useState(false);
  const [showCreateGroupModal, setShowCreateGroupModal] = useState(false);
  const [showJoinGroupModal, setShowJoinGroupModal] = useState(false);
  const [showInviteMemberModal, setShowInviteMemberModal] = useState(false);
  const [familyCall, setFamilyCall] = useState<{ type: CallType } | null>(null);
  const [showFamilyCallPreflight, setShowFamilyCallPreflight] = useState(false);
  const [joinModalCode, setJoinModalCode] = useState('');
  const [joinStep, setJoinStep] = useState<'code' | 'relationship'>('code');
  const [pendingJoinGroup, setPendingJoinGroup] = useState<{
    groupId: string;
    groupName: string;
    code: string;
  } | null>(null);
  const [joinRelationship, setJoinRelationship] = useState<Relationship | ''>('');
  const [successToast, setSuccessToast] = useState('');
  const [notice, setNotice] = useState('');
  const activeGroup = groups.find((g) => g.id === activeGroupId);
  const isActiveGroupAdmin = activeGroup?.adminUid === firebaseUser?.uid;
  const { requests: incomingConnectRequests } = useIncomingConnectRequests(
    isActiveGroupAdmin ? activeGroupId : undefined
  );
  const { pending: pendingMinorJoins } = useMinorJoinRequests(firebaseUser?.uid);

  // A group just created takes a moment to show up in the list. Keep it chosen.
  const [createdGroupId, setCreatedGroupId] = useState('');

  useEffect(() => {
    if (groups.length === 0) {
      if (!createdGroupId) setActiveGroupId('');
      return;
    }
    if (groups.some((g) => g.id === createdGroupId)) {
      setCreatedGroupId('');
    } else if (createdGroupId && activeGroupId === createdGroupId) {
      return;
    }
    if (!activeGroupId || !groups.some((g) => g.id === activeGroupId)) {
      setActiveGroupId(groups[0].id);
    }
  }, [groups, activeGroupId, createdGroupId]);

  const webrtc = useWebRTC({
    callId: activeCall?.callId ?? '',
    uid: firebaseUser?.uid ?? '',
    isInitiator: activeCall?.isInitiator ?? false,
    callType: activeCall?.type ?? 'voice',
  });
  const { startCall, endCall, callStatus } = webrtc;

  useEffect(() => {
    if (activeCall?.isInitiator && activeCall.callId) {
      void startCall();
    }
    // Only trigger when a new call session begins
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [activeCall?.callId]);

  const handleEndCall = useCallback(() => {
    const callId = activeCall?.callId;
    endCall();
    setActiveCall(null);
    if (callId) {
      void endCallSession(callId).catch(() => undefined);
    }
  }, [activeCall?.callId, endCall]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId) return;

    const unsubscribe = onSnapshot(
      doc(getDb(), 'callSessions', activeCall.callId),
      (snap) => {
        const status = snap.data()?.status;
        if (status === 'skipped' || status === 'ended' || status === 'no_answer') {
          if (!snap.data()?.answeredAt) {
            const callId = activeCall.callId;
            const participantName = activeCall.participantName;
            setNotice(`${participantName} didn’t answer.`);
            // Asked for before endCall() clears the call away.
            void readCallReply(callId).then((reply) => {
              if (reply) setNotice(`${quickReplyFrom(participantName, reply)}.`);
            });
          }
          endCall();
          setActiveCall(null);
        }
      },
      (err) => {
        console.error('[home] call session listener failed:', err);
      }
    );

    return unsubscribe;
  }, [activeCall?.callId, activeCall?.isInitiator, activeCall?.participantName, endCall]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId) return;
    if (callStatus !== 'ringing') return;

    const timer = window.setTimeout(() => {
      setNotice(`${activeCall.participantName} didn’t answer.`);
      void endCallSession(activeCall.callId, 'no_answer').catch(() => undefined);
      endCall();
      setActiveCall(null);
    }, CALL_RING_TIMEOUT_MS);

    return () => window.clearTimeout(timer);
  }, [
    activeCall?.callId,
    activeCall?.isInitiator,
    activeCall?.participantName,
    callStatus,
    endCall,
  ]);

  useEffect(() => {
    if (!activeCall?.isInitiator || !activeCall.callId) return;
    if (callStatus !== 'active') return;

    void updateCallSession(activeCall.callId, {
      status: 'active',
      answeredAt: Date.now(),
    }).catch(() => undefined);
  }, [activeCall?.callId, activeCall?.isInitiator, callStatus]);

  const startPrivateCall = async (member: FamilyMember, type: 'voice' | 'video') => {
    if (!firebaseUser || !activeGroupId) return;
    const callId = `call_${Date.now()}_${firebaseUser.uid}`;
    try {
      await registerCallParticipants(callId, [firebaseUser.uid, member.uid]);
      await setDoc(doc(getDb(), 'callSessions', callId), {
        groupId: activeGroupId,
        callerUid: firebaseUser.uid,
        callerName: userProfile?.displayName ?? 'Unknown',
        receiverUid: member.uid,
        receiverName: member.displayName,
        receiverUids: [member.uid],
        type,
        status: 'ringing',
        startedAt: Date.now(),
        answeredAt: null,
        endedAt: null,
      });
      void ringPhones(callId);
    } catch (err) {
      console.error('[home] could not start the call:', err);
      setNotice(friendlyError(err, 'The call didn’t start. Please try again.'));
      return;
    }
    setActiveCall({
      callId,
      type,
      participantName: member.displayName,
      participantPhotoURL: member.photoURL,
      isInitiator: true,
    });
  };

  const openFamilyCallPreflight = () => {
    if (!firebaseUser || !activeGroupId) return;
    const receivers = members.filter((m) => m.uid !== firebaseUser.uid);
    if (receivers.length === 0) {
      setNotice('There’s no one else to call yet.');
      return;
    }
    setShowFamilyCallPreflight(true);
  };

  const createFamilyGroup = async () => {
    if (!firebaseUser) return;

    const name = newGroupName.trim();
    if (!name) {
      setGroupActionError('Please enter a name for your family.');
      return;
    }

    setCreatingGroup(true);
    setGroupActionError('');

    try {
      refuseOffensiveText(name);
      const groupRef = doc(collection(getDb(), 'familyGroups'));
      const memberRef = doc(
        getDb(),
        'familyMembers',
        familyMemberDocId(firebaseUser.uid, groupRef.id)
      );
      const inviteCode = generateInviteCode();
      const now = Date.now();
      const batch = writeBatch(getDb());

      batch.set(groupRef, {
        name,
        adminUid: firebaseUser.uid,
        memberUids: [firebaseUser.uid],
        inviteCode,
        connectedGroupIds: [],
        createdAt: now,
      });
      batch.set(memberRef, {
        uid: firebaseUser.uid,
        groupId: groupRef.id,
        displayName: userProfile?.displayName ?? 'Me',
        phone: userProfile?.phone ?? '',
        photoURL: userProfile?.photoURL ?? '',
        relationship: 'admin',
        role: 'admin',
        joinedAt: now,
      });
      batch.set(doc(getDb(), 'inviteCodeIndex', inviteCode), {
        groupId: groupRef.id,
        groupName: name,
        adminUid: firebaseUser.uid,
        createdAt: now,
      });

      await batch.commit();
      setNewGroupName('');
      setGroupActionError('');
      setShowCreateGroupModal(false);
      setCreatedGroupId(groupRef.id);
      setActiveGroupId(groupRef.id);
      setShowInviteMemberModal(true);
    } catch (err) {
      console.error('Failed to create family group:', err);
      setGroupActionError(friendlyError(err, 'We couldn’t create your family. Please try again.'));
    } finally {
      setCreatingGroup(false);
    }
  };

  const resetJoinFlow = () => {
    setJoinStep('code');
    setPendingJoinGroup(null);
    setJoinRelationship('');
    setJoinModalCode('');
    setGroupActionError('');
  };

  const openJoinGroupModal = (prefillCode = '') => {
    resetJoinFlow();
    if (prefillCode) {
      setJoinModalCode(
        prefillCode
          .replace(/[^A-Z0-9]/gi, '')
          .toUpperCase()
          .slice(0, 6)
      );
    }
    setShowJoinGroupModal(true);
  };

  const validateJoinCode = async (code: string) => {
    if (!firebaseUser) return;

    const normalized = code
      .replace(/[^A-Z0-9]/gi, '')
      .toUpperCase()
      .slice(0, 6);
    if (normalized.length !== 6) {
      setGroupActionError('Codes have 6 letters or numbers. Please check yours.');
      return;
    }

    setJoiningGroup(true);
    setGroupActionError('');

    try {
      const group = await findGroupByInviteCode(normalized);
      if (!group) {
        setGroupActionError('We couldn’t find a family with that code. Please check it.');
        return;
      }

      const memberSnap = await getDoc(
        doc(getDb(), 'familyMembers', familyMemberDocId(firebaseUser.uid, group.id))
      );
      if (memberSnap.exists()) {
        setGroupActionError('You’re already in this family.');
        return;
      }

      setPendingJoinGroup({
        groupId: group.id,
        groupName: group.name ?? 'this family',
        code: normalized,
      });
      setJoinModalCode(normalized);
      setJoinStep('relationship');
      setShowJoinGroupModal(true);
    } catch (err) {
      console.error('Failed to validate invite code:', err);
      setGroupActionError(friendlyError(err, 'We couldn’t check that code. Please try again.'));
    } finally {
      setJoiningGroup(false);
    }
  };

  const joinFamilyGroup = async () => {
    if (!firebaseUser || !pendingJoinGroup) return;
    if (!joinRelationship || joinRelationship === 'admin') {
      setGroupActionError('Please choose how you’re related.');
      return;
    }

    setJoiningGroup(true);
    setGroupActionError('');

    try {
      const { groupId, groupName, code } = pendingJoinGroup;

      const group = await findGroupByInviteCode(code);
      if (!group) {
        setGroupActionError('We couldn’t find a family with that code. Please check it.');
        setJoinStep('code');
        setPendingJoinGroup(null);
        return;
      }

      const memberSnap = await getDoc(
        doc(getDb(), 'familyMembers', familyMemberDocId(firebaseUser.uid, groupId))
      );
      if (memberSnap.exists()) {
        setGroupActionError('You’re already in this family.');
        setJoinStep('code');
        setPendingJoinGroup(null);
        return;
      }

      const threshold = await getMinorAgeThreshold();
      const profileForMinorCheck = {
        dateOfBirth: userProfile?.dateOfBirth,
        isMinor: userProfile?.isMinor,
      };

      if (isUserMinor(profileForMinorCheck, threshold)) {
        if (!userProfile?.dateOfBirth) {
          setGroupActionError('Please add your date of birth in Settings before joining a family.');
          return;
        }

        await submitMinorJoinRequest({
          user: {
            uid: firebaseUser.uid,
            displayName: userProfile?.displayName ?? 'Me',
            email: userProfile?.email ?? firebaseUser.email ?? '',
            dateOfBirth: userProfile.dateOfBirth,
          },
          groupId,
          groupName,
          relationship: joinRelationship,
        });

        setShowJoinGroupModal(false);
        resetJoinFlow();
        setSuccessToast(`We’ve asked the ${groupName} admin to let you in.`);
        return;
      }

      await addUserToFamilyGroup({
        uid: firebaseUser.uid,
        groupId,
        displayName: userProfile?.displayName ?? 'Me',
        phone: userProfile?.phone ?? '',
        photoURL: userProfile?.photoURL ?? '',
        relationship: joinRelationship,
        inviteCode: code,
      });

      setActiveGroupId(groupId);
      setShowJoinGroupModal(false);
      resetJoinFlow();
      setSuccessToast(`Welcome to ${groupName}!`);
    } catch (err) {
      console.error('Failed to join family group:', err);
      setGroupActionError(
        friendlyError(err, 'We couldn’t add you to that family. Please try again.')
      );
    } finally {
      setJoiningGroup(false);
    }
  };

  const handleConnectFamilies = async (inviteCode: string) => {
    if (!firebaseUser || !activeGroup) return;
    await createConnectRequest({
      fromGroupId: activeGroupId,
      fromGroupName: activeGroup.name,
      targetInviteCode: inviteCode,
      requestedByUid: firebaseUser.uid,
      requestedByName: userProfile?.displayName ?? 'Group admin',
    });
  };

  const loading = groupsLoading || membersLoading;

  return (
    <AuthGuard>
      <AppShell>
        {activeCall && (
          <CallOverlay
            call={webrtc}
            participantName={activeCall.participantName}
            participantPhotoURL={activeCall.participantPhotoURL}
            onEndCall={handleEndCall}
          />
        )}

        {familyCall && firebaseUser && activeGroupId && (
          <FamilyCallQueue
            members={members}
            groupId={activeGroupId}
            groupAdminUid={activeGroup?.adminUid ?? ''}
            callerUid={firebaseUser.uid}
            callerName={userProfile?.displayName ?? 'Unknown'}
            callType={familyCall.type}
            onClose={() => setFamilyCall(null)}
          />
        )}

        {firebaseUser && (
          <FamilyCallPreflightModal
            open={showFamilyCallPreflight}
            members={members}
            groupAdminUid={activeGroup?.adminUid ?? ''}
            currentUid={firebaseUser.uid}
            onClose={() => setShowFamilyCallPreflight(false)}
            onStart={(type) => {
              setShowFamilyCallPreflight(false);
              setFamilyCall({ type });
            }}
          />
        )}

        <div className="mb-6">
          <h1 className="text-2xl font-bold text-navy">
            Hello, {userProfile?.displayName?.split(' ')[0] ?? 'there'} 👋
          </h1>
          <p className="text-navy/60">
            {groups.length > 0 ? 'Who would you like to talk to?' : 'Let’s find your family.'}
          </p>
        </div>

        <MinorJoinPendingBanner pending={pendingMinorJoins} />

        {groupsError && !groupsError.includes('permission') && (
          <div role="alert" className="mb-6 rounded-xl bg-red-50 px-4 py-3 text-red-700">
            <p className="font-semibold">We couldn’t load your family</p>
            <p className="mt-1 text-sm">Check your internet connection, then refresh this page.</p>
          </div>
        )}

        {groupsLoading ? (
          <div className="flex justify-center py-12">
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
          </div>
        ) : groupsError && groups.length === 0 ? null : groups.length === 0 ? (
          <div className="space-y-4">
            {groupActionError && !showCreateGroupModal && !showJoinGroupModal && (
              <div role="alert" className="rounded-xl bg-red-50 px-4 py-3 text-red-700">
                {groupActionError}
              </div>
            )}
            <div className="card">
              <h2 className="text-lg font-bold text-navy">Did someone send you a code?</h2>
              <p className="mb-4 mt-1 text-navy/70">
                Your family is already here. Type the code to join them.
              </p>
              <button
                type="button"
                onClick={() => openJoinGroupModal()}
                className="btn-primary w-full"
              >
                I have a code
              </button>
            </div>
            <div className="card">
              <h2 className="text-lg font-bold text-navy">Are you the first one here?</h2>
              <p className="mb-4 mt-1 text-navy/70">
                Start your family, then we’ll help you invite everyone.
              </p>
              <button
                type="button"
                onClick={() => {
                  setGroupActionError('');
                  setShowCreateGroupModal(true);
                }}
                className="btn-secondary w-full"
              >
                Start a new family
              </button>
            </div>
          </div>
        ) : (
          <>
            <div className="mb-6">
              <GroupSwitcher
                groups={groups}
                activeGroupId={activeGroupId}
                currentUid={firebaseUser?.uid ?? ''}
                onGroupChange={setActiveGroupId}
                onCreateGroup={() => {
                  setGroupActionError('');
                  setShowCreateGroupModal(true);
                }}
                onJoinGroup={openJoinGroupModal}
              />
            </div>

            {isActiveGroupAdmin && (
              <ConnectRequestsInbox
                requests={incomingConnectRequests}
                reviewerUid={firebaseUser?.uid ?? ''}
                onResponded={() => undefined}
              />
            )}

            {isActiveGroupAdmin && members.some((m) => m.relationshipPending) && (
              <div className="mb-6 rounded-xl border border-amber-200 bg-amber-50 px-4 py-3 text-sm text-amber-900">
                <p className="font-semibold">
                  {members.filter((m) => m.relationshipPending).length} new{' '}
                  {members.filter((m) => m.relationshipPending).length === 1 ? 'person' : 'people'}{' '}
                  joined your family
                </p>
                <p className="mt-1 text-amber-800">
                  <Link href="/settings" className="font-semibold underline">
                    Choose how they’re related
                  </Link>
                </p>
              </div>
            )}

            {loading ? (
              <div className="flex justify-center py-12">
                <div className="h-8 w-8 animate-spin rounded-full border-4 border-navy/20 border-t-navy" />
              </div>
            ) : (
              <ContactList
                groupId={activeGroupId}
                members={members}
                groupAdminUid={activeGroup?.adminUid ?? ''}
                currentUid={firebaseUser?.uid ?? ''}
                isAdmin={Boolean(isActiveGroupAdmin)}
                onInviteMember={() => setShowInviteMemberModal(true)}
                onCall={startPrivateCall}
              />
            )}

            {!loading && members.some((m) => m.uid !== firebaseUser?.uid) && (
              <div className="mt-6">
                <button
                  type="button"
                  onClick={openFamilyCallPreflight}
                  className="btn-navy flex w-full items-center justify-center gap-3 py-4 text-lg"
                >
                  <Phone className="h-6 w-6" />
                  Call everyone
                </button>
                <p className="mt-2 text-center text-sm text-navy/60">
                  Calls each person in turn. Everyone who answers joins the same call.
                </p>
              </div>
            )}

            {activeGroup && firebaseUser && (
              <DoorbellCard
                key={activeGroup.id}
                groupId={activeGroup.id}
                groupName={activeGroup.name}
                uid={firebaseUser.uid}
                name={userProfile?.displayName ?? ''}
                onMessage={setNotice}
              />
            )}

            <ConnectedGroupsSection
              activeGroup={activeGroup}
              groups={groups}
              currentUid={firebaseUser?.uid ?? ''}
              onCall={startPrivateCall}
            />

            {isActiveGroupAdmin && (
              <div className="mt-8">
                <button
                  type="button"
                  onClick={() => setShowConnectModal(true)}
                  className="btn-secondary flex w-full items-center justify-center gap-2"
                >
                  <Link2 className="h-5 w-5" />
                  Link another family
                </button>
                <p className="mt-2 text-center text-sm text-navy/60">
                  For example your in-laws, so you can call each other.
                </p>
              </div>
            )}
          </>
        )}

        <ConnectFamiliesModal
          open={showConnectModal}
          onClose={() => setShowConnectModal(false)}
          onSubmit={handleConnectFamilies}
          isGroupAdmin={Boolean(isActiveGroupAdmin)}
        />

        <CreateGroupModal
          open={showCreateGroupModal}
          name={newGroupName}
          loading={creatingGroup}
          error={groupActionError}
          onNameChange={(value) => {
            setNewGroupName(value);
            if (groupActionError) setGroupActionError('');
          }}
          onSubmit={createFamilyGroup}
          onClose={() => {
            setShowCreateGroupModal(false);
            setGroupActionError('');
          }}
        />

        <JoinGroupModal
          open={showJoinGroupModal}
          step={joinStep}
          code={joinModalCode}
          groupName={pendingJoinGroup?.groupName ?? ''}
          relationship={joinRelationship}
          loading={joiningGroup}
          error={groupActionError}
          onCodeChange={(value) => {
            setJoinModalCode(value);
            if (groupActionError) setGroupActionError('');
          }}
          onRelationshipChange={setJoinRelationship}
          onValidateCode={() => validateJoinCode(joinModalCode)}
          onConfirmJoin={joinFamilyGroup}
          onBack={() => {
            setJoinStep('code');
            setPendingJoinGroup(null);
            setGroupActionError('');
          }}
          onClose={() => {
            setShowJoinGroupModal(false);
            resetJoinFlow();
          }}
        />

        {activeGroup && (
          <InviteMemberModal
            open={showInviteMemberModal}
            groupName={activeGroup.name}
            inviteCode={activeGroup.inviteCode}
            groupId={activeGroup.id}
            adminUid={activeGroup.adminUid}
            onClose={() => setShowInviteMemberModal(false)}
            onCopied={() => setSuccessToast('Code copied')}
          />
        )}

        <Toast
          message={notice}
          open={Boolean(notice)}
          onClose={() => setNotice('')}
          durationMs={6000}
          tone="info"
        />
        <Toast
          message={successToast}
          open={Boolean(successToast)}
          onClose={() => setSuccessToast('')}
        />
      </AppShell>
    </AuthGuard>
  );
}
