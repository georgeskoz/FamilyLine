import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/call_history.dart';
import '../core/constants.dart';
import '../core/content_filter.dart';
import '../core/profile_image.dart';
import '../l10n/l10n.dart';
import '../models/call_session_model.dart';
import '../models/connect_request_model.dart';
import '../models/family_group_model.dart';
import '../models/family_member_model.dart';
import '../models/album_model.dart';
import '../models/announcement_model.dart';
import '../models/chat_message_model.dart';
import '../models/conversation_model.dart';
import '../models/doorbell_event_model.dart';
import '../models/moment_model.dart';
import '../models/report_model.dart';
import '../models/user_model.dart';
import 'call_signaling.dart';
import 'phone_directory.dart';

class InviteLookup {
  const InviteLookup({
    required this.groupId,
    required this.groupName,
    required this.adminUid,
    required this.inviteCode,
  });

  final String groupId;
  final String groupName;
  final String adminUid;
  final String inviteCode;
}

enum JoinGroupResult { joined, pendingApproval }

class FirestoreService {
  FirestoreService(this._db);

  final FirebaseFirestore _db;

  CollectionReference<Map<String, dynamic>> get _users =>
      _db.collection('users');
  CollectionReference<Map<String, dynamic>> get _groups =>
      _db.collection('familyGroups');
  CollectionReference<Map<String, dynamic>> get _members =>
      _db.collection('familyMembers');
  CollectionReference<Map<String, dynamic>> get _calls =>
      _db.collection('callSessions');
  CollectionReference<Map<String, dynamic>> get _moments =>
      _db.collection('moments');
  CollectionReference<Map<String, dynamic>> get _connectRequests =>
      _db.collection('connectRequests');
  CollectionReference<Map<String, dynamic>> get _inviteIndex =>
      _db.collection('inviteCodeIndex');
  CollectionReference<Map<String, dynamic>> get _albums =>
      _db.collection('albums');
  CollectionReference<Map<String, dynamic>> get _media =>
      _db.collection('media');
  CollectionReference<Map<String, dynamic>> get _conversations =>
      _db.collection('conversations');
  CollectionReference<Map<String, dynamic>> get _doorbellEvents =>
      _db.collection('doorbellEvents');
  CollectionReference<Map<String, dynamic>> get _announcements =>
      _db.collection('announcements');

  /// One document per phone number, so a number can be looked up but the
  /// people in it can't be listed.
  CollectionReference<Map<String, dynamic>> get _phoneDirectory =>
      _db.collection('phoneDirectory');

  CollectionReference<Map<String, dynamic>> get _voipTokens =>
      _db.collection('voipTokens');

  /// One document per phone, so a phone only ever rings for the person who
  /// signed in on it last.
  Future<void> saveVoipToken({
    required String uid,
    required String token,
    required String environment,
  }) {
    return _voipTokens.doc(token).set({
      'uid': uid,
      'environment': environment,
      'updatedAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> deleteVoipToken(String token) => _voipTokens.doc(token).delete();

  Future<UserModel?> getUser(String uid) async {
    final snap = await _users.doc(uid).get();
    if (!snap.exists) return null;
    return UserModel.fromFirestore(snap.data()!, snap.id);
  }

  Stream<UserModel?> watchUser(String uid) {
    return _users.doc(uid).snapshots().map((snap) {
      if (!snap.exists) return null;
      return UserModel.fromFirestore(snap.data()!, snap.id);
    });
  }

  Future<void> createUser(UserModel user) {
    return _users.doc(user.uid).set(user.toFirestore());
  }

  /// Relatives see the name, phone and photo stored on each family roster, so
  /// those changes are copied there too.
  Future<void> updateUser(String uid, Map<String, dynamic> patch) async {
    final shared = Map.of(patch)
      ..removeWhere((key, _) => !const {'displayName', 'phone', 'photoURL'}.contains(key));
    final batch = _db.batch()..update(_users.doc(uid), patch);
    if (shared.isNotEmpty) {
      final memberships = await _members.where('uid', isEqualTo: uid).get();
      for (final member in memberships.docs) {
        batch.update(member.reference, shared);
      }
    }
    await batch.commit();
  }

  /// Saves a new profile photo on the profile and on every family roster, which
  /// is where relatives see it.
  Future<void> updateProfilePhoto(String uid, String photoURL) async {
    final memberships = await _members.where('uid', isEqualTo: uid).get();
    final batch = _db.batch();
    batch.update(_users.doc(uid), {'photoURL': photoURL});
    for (final member in memberships.docs) {
      batch.update(member.reference, {'photoURL': photoURL});
    }
    await batch.commit();
  }

  /// Lets anyone who knows [number] find [profile] by it, or nobody if it is
  /// null. False if someone else already uses that number.
  Future<bool> listPhoneNumber(UserModel profile, String? number) async {
    final uid = profile.uid;
    final old = profile.directoryNumber;
    final entry = {'uid': uid, 'displayName': profile.displayName};

    final batch = _db.batch();
    var changed = false;
    if (old.isNotEmpty && old != number) {
      final oldEntry = await _phoneDirectory.doc(old).get();
      if (oldEntry.data()?['uid'] == uid) batch.delete(oldEntry.reference);
      changed = true;
    }
    String? holder;
    if (number != null) {
      final current = (await _phoneDirectory.doc(number).get()).data();
      holder = current?['uid'] as String?;
      if (old != number || !mapEquals(current, entry)) {
        batch.set(_phoneDirectory.doc(number), entry);
        changed = true;
      }
    }
    if (!changed) return true;
    batch.update(_users.doc(uid), {'directoryNumber': number ?? ''});
    try {
      await batch.commit();
      return true;
    } on FirebaseException catch (e) {
      // The rules let go of a number once its holder has stopped using it.
      if (e.code != 'permission-denied' || holder == null || holder == uid) rethrow;
      if (old.isNotEmpty) await listPhoneNumber(profile, null);
      return false;
    }
  }

  Future<DirectoryPerson?> findByPhoneNumber(String number) async {
    final data =
        (await _phoneDirectory.doc(number).get(const GetOptions(source: Source.server))).data();
    if (data == null) return null;
    return DirectoryPerson(
      uid: data['uid'] as String,
      displayName: data['displayName'] as String? ?? '',
      number: number,
    );
  }

  Future<void> acceptTerms(String uid) => _users.doc(uid).update({
        'acceptedTerms': termsVersion,
        'acceptedTermsAt': DateTime.now().millisecondsSinceEpoch,
      });

  /// Stops [otherUid] calling and messaging [uid]. The security rules and the
  /// server that rings phones read the same list.
  Future<void> blockPerson(String uid, String otherUid, String name) =>
      _users.doc(uid).update({FieldPath(['blockedPeople', otherUid]): name});

  Future<void> unblockPerson(String uid, String otherUid) =>
      _users.doc(uid).update({FieldPath(['blockedPeople', otherUid]): FieldValue.delete()});

  /// Sends a report to the admin panel and hides the content from [reporterUid].
  Future<void> sendReport({
    required String reporterUid,
    required ReportTarget target,
    required ReportReason reason,
    String note = '',
  }) {
    final batch = _db.batch()
      ..set(_db.collection('reports').doc(), {
        'reporterUid': reporterUid,
        'reason': reason.name,
        'note': note.trim(),
        'status': 'open',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
        ...target.toFirestore(),
      });
    if (target.type != ReportType.person) {
      batch.update(_users.doc(reporterUid), {
        'hiddenContent': FieldValue.arrayUnion([target.id]),
      });
    }
    return batch.commit();
  }

  Stream<List<FamilyGroupModel>> watchGroupsForUser(String uid) {
    // A new group appears here before the server has saved it. Loading its
    // members that early is refused, so wait for the server's confirmation.
    final savedGroupIds = <String>{};
    return _groups
        .where('memberUids', arrayContains: uid)
        .snapshots(includeMetadataChanges: true)
        .map((snap) {
      savedGroupIds.addAll(
        snap.docs.where((d) => !d.metadata.hasPendingWrites).map((d) => d.id),
      );
      return snap.docs
          .where((d) => savedGroupIds.contains(d.id))
          .map((d) => FamilyGroupModel.fromFirestore(d.data(), d.id))
          .where((g) => g.archived != true)
          .toList();
    });
  }

  Future<FamilyGroupModel?> getGroup(String groupId) async {
    final snap = await _groups.doc(groupId).get();
    if (!snap.exists) return null;
    return FamilyGroupModel.fromFirestore(snap.data()!, snap.id);
  }

  Future<Map<String, dynamic>?> lookupInviteCode(String code) async {
    final snap = await _inviteIndex.doc(code.toUpperCase()).get();
    if (snap.exists) return snap.data();
    return null;
  }

  Stream<List<FamilyMemberModel>> watchMembers(String groupId) {
    return _members
        .where('groupId', isEqualTo: groupId)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => FamilyMemberModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Future<void> updateMemberRelationship(
    String uid,
    String groupId,
    Relationship relationship,
  ) {
    final docId = familyMemberDocId(uid, groupId);
    return _members.doc(docId).update({
      'relationship': relationship.key,
      'relationshipPending': false,
    });
  }

  Future<({String id, String inviteCode})> createFamilyGroup({
    required String name,
    required UserModel user,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw Exception(l10n.pleaseEnterANameForYour);
    }
    refuseOffensiveText([trimmed]);

    final groupRef = _groups.doc();
    final inviteCode = generateInviteCode();
    final now = DateTime.now().millisecondsSinceEpoch;
    final memberId = familyMemberDocId(user.uid, groupRef.id);
    final batch = _db.batch();

    batch.set(groupRef, {
      'name': trimmed,
      'adminUid': user.uid,
      'memberUids': [user.uid],
      'inviteCode': inviteCode,
      'connectedGroupIds': <String>[],
      'createdAt': now,
    });
    batch.set(_members.doc(memberId), {
      'uid': user.uid,
      'groupId': groupRef.id,
      'displayName': user.displayName.isEmpty ? 'Me' : user.displayName,
      'phone': user.phone,
      'photoURL': user.photoURL,
      'relationship': 'admin',
      'role': 'admin',
      'joinedAt': now,
    });
    batch.set(_inviteIndex.doc(inviteCode), {
      'groupId': groupRef.id,
      'groupName': trimmed,
      'adminUid': user.uid,
      'createdAt': now,
    });

    await batch.commit();
    return (id: groupRef.id, inviteCode: inviteCode);
  }

  Future<void> deleteFamilyGroup({
    required String groupId,
    required String adminUid,
    required String inviteCode,
  }) async {
    final batch = _db.batch();
    batch.delete(_groups.doc(groupId));
    batch.delete(_members.doc(familyMemberDocId(adminUid, groupId)));
    if (inviteCode.trim().isNotEmpty) {
      batch.delete(_inviteIndex.doc(inviteCode.trim().toUpperCase()));
    }
    await batch.commit();
  }

  /// The family's own people, straight from the server. Choosing who takes over
  /// a family, or whether anyone is left in it, must not rely on a stale copy.
  /// People who are only here through a linked family are left out.
  Future<List<FamilyMemberModel>> fetchMembers(FamilyGroupModel group) async {
    final snap = await _members
        .where('groupId', isEqualTo: group.id)
        .get(const GetOptions(source: Source.server));
    return snap.docs
        .map((d) => FamilyMemberModel.fromFirestore(d.data(), d.id))
        .where((m) => group.memberUids.contains(m.uid))
        .toList();
  }

  // The changes below use transactions, not batches: a batch made without a
  // connection is saved up and applied later, which nobody expects here.

  Future<FamilyGroupModel> _groupIn(Transaction tx, String groupId) async {
    final snap = await tx.get(_groups.doc(groupId));
    if (!snap.exists) throw Exception(l10n.thisFamilyNoLongerExists);
    return FamilyGroupModel.fromFirestore(snap.data()!, snap.id);
  }

  Future<FamilyGroupModel> _groupRunBy(Transaction tx, String groupId, String adminUid) async {
    final group = await _groupIn(tx, groupId);
    if (group.adminUid != adminUid) {
      throw Exception(l10n.onlyTheFamilyAdminCanDo);
    }
    return group;
  }

  static const _adminMembership = {
    'role': 'admin',
    'relationship': 'admin',
    'relationshipPending': false,
  };

  /// Makes someone else the admin. The old admin stays as a member and is asked
  /// how they are related, because "admin" was stored in its place.
  Future<void> transferFamilyAdmin({
    required String groupId,
    required String adminUid,
    required String newAdminUid,
  }) {
    return _db.runTransaction((tx) async {
      final group = await _groupRunBy(tx, groupId, adminUid);
      final newMember = _members.doc(familyMemberDocId(newAdminUid, groupId));
      final oldMember = _members.doc(familyMemberDocId(adminUid, groupId));
      final newSnap = await tx.get(newMember);
      final oldSnap = await tx.get(oldMember);
      if (!newSnap.exists || !group.memberUids.contains(newAdminUid)) {
        throw Exception(l10n.thatPersonIsNoLongerIn);
      }

      tx.update(_groups.doc(groupId), {'adminUid': newAdminUid});
      tx.update(newMember, _adminMembership);
      if (oldSnap.exists) {
        tx.update(oldMember, {
          'role': 'member',
          'relationship': 'cousin',
          'relationshipPending': true,
        });
      }
    });
  }

  /// Takes someone out of the family. The family code changes with it, or they
  /// could walk straight back in with the one they already have.
  Future<void> removeFamilyMember({
    required String groupId,
    required String adminUid,
    required String memberUid,
  }) {
    if (memberUid == adminUid) {
      throw Exception(l10n.toLeaveTheFamilyYourselfChoose);
    }
    final newCode = generateInviteCode();
    return _db.runTransaction((tx) async {
      final group = await _groupRunBy(tx, groupId, adminUid);
      final member = _members.doc(familyMemberDocId(memberUid, groupId));
      final memberSnap = await tx.get(member);
      final oldCode = await _codeIndexIn(tx, group);

      tx.update(_groups.doc(groupId), {
        'memberUids': FieldValue.arrayRemove([memberUid]),
        'inviteCode': newCode,
      });
      if (memberSnap.exists) tx.delete(member);
      if (oldCode != null) tx.delete(oldCode);
      tx.set(_inviteIndex.doc(newCode), {
        'groupId': groupId,
        'groupName': group.name,
        'adminUid': adminUid,
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  /// The lookup entry for the family's current code, if it has one. Deleting an
  /// entry that isn't there is refused by the security rules.
  Future<DocumentReference<Map<String, dynamic>>?> _codeIndexIn(
    Transaction tx,
    FamilyGroupModel group,
  ) async {
    final code = normalizeInviteCode(group.inviteCode);
    if (code.isEmpty) return null;
    final snap = await tx.get(_inviteIndex.doc(code));
    return snap.data()?['groupId'] == group.id ? snap.reference : null;
  }

  /// Leaves a family. An admin must name [newAdminUid] to take over, unless
  /// nobody else is left. Then the family is archived, as the admin panel does:
  /// everything in it is kept, and FamilyLine support can bring it back.
  Future<void> leaveFamilyGroup({
    required FamilyGroupModel group,
    required String uid,
    String? newAdminUid,
  }) async {
    final onlyLinkedThroughThis = await _linkedOnlyThrough(group, uid);
    if (group.adminUid == uid && newAdminUid == null) {
      final fresh = await _groups.doc(group.id).get(const GetOptions(source: Source.server));
      if (!fresh.exists) throw Exception(l10n.thisFamilyNoLongerExists);
      final people =
          await fetchMembers(FamilyGroupModel.fromFirestore(fresh.data()!, fresh.id));
      if (people.any((m) => m.uid != uid)) {
        throw Exception(l10n.someoneElseIsInThisFamily);
      }
    }

    await _db.runTransaction((tx) async {
      final current = await _groupIn(tx, group.id);
      final groupRef = _groups.doc(group.id);
      final ownRef = _members.doc(familyMemberDocId(uid, group.id));
      final ownSnap = await tx.get(ownRef);

      if (current.adminUid != uid) {
        tx.update(groupRef, {
          'memberUids': FieldValue.arrayRemove([uid]),
        });
        if (ownSnap.exists) tx.delete(ownRef);
      } else if (newAdminUid != null) {
        final newRef = _members.doc(familyMemberDocId(newAdminUid, group.id));
        final newSnap = await tx.get(newRef);
        if (!newSnap.exists || !current.memberUids.contains(newAdminUid)) {
          throw Exception(l10n.thatPersonIsNoLongerIn);
        }
        tx.update(groupRef, {
          'adminUid': newAdminUid,
          'memberUids': FieldValue.arrayRemove([uid]),
        });
        tx.update(newRef, _adminMembership);
        if (ownSnap.exists) tx.delete(ownRef);
      } else if (group.adminUid != uid) {
        throw Exception(l10n.youreTheFamilyAdminNowPlease);
      } else {
        final code = await _codeIndexIn(tx, current);
        tx.update(groupRef, {'archived': true});
        // Nobody should be able to join a family that is closed.
        if (code != null) tx.delete(code);
      }

      for (final linked in onlyLinkedThroughThis) {
        tx.update(linked, {
          'memberUids': FieldValue.arrayRemove([uid]),
        });
      }
    });
  }

  /// Linking two families puts everyone on both lists. These are the linked
  /// families [uid] would keep seeing after leaving [group] without having any
  /// other reason to be in them.
  Future<List<DocumentReference<Map<String, dynamic>>>> _linkedOnlyThrough(
    FamilyGroupModel group,
    String uid,
  ) async {
    final linkedIds = group.connectedGroupIds ?? const [];
    if (linkedIds.isEmpty) return const [];

    const server = GetOptions(source: Source.server);
    final memberships = await _members.where('uid', isEqualTo: uid).get(server);
    final own = {for (final m in memberships.docs) m.data()['groupId']};
    // Older accounts can lack a record; never take those out by guesswork.
    if (!own.contains(group.id)) return const [];

    final families = await _groups.where('memberUids', arrayContains: uid).get(server);
    return [
      for (final doc in families.docs)
        if (linkedIds.contains(doc.id) &&
            !own.contains(doc.id) &&
            doc.data()['adminUid'] != uid &&
            !List<String>.from(doc.data()['connectedGroupIds'] as List? ?? [])
                .any((id) => id != group.id && own.contains(id)))
          doc.reference,
    ];
  }

  Future<InviteLookup?> findGroupByInviteCode(String code) async {
    final normalized = normalizeInviteCode(code);
    if (normalized.length != 6) return null;

    try {
      final indexSnap = await _inviteIndex.doc(normalized).get();
      if (indexSnap.exists) {
        final data = indexSnap.data()!;
        return InviteLookup(
          groupId: data['groupId'] as String? ?? '',
          groupName: data['groupName'] as String? ?? l10n.thisFamily,
          adminUid: data['adminUid'] as String? ?? '',
          inviteCode: normalized,
        );
      }
    } on FirebaseException catch (err) {
      if (err.code != 'permission-denied') rethrow;
    }

    try {
      final legacy =
          await _groups.where('inviteCode', isEqualTo: normalized).limit(1).get();
      if (legacy.docs.isEmpty) return null;

      final doc = legacy.docs.first;
      final data = doc.data();
      final lookup = InviteLookup(
        groupId: doc.id,
        groupName: data['name'] as String? ?? l10n.thisFamily,
        adminUid: data['adminUid'] as String? ?? '',
        inviteCode: normalized,
      );
      await syncInviteCodeIndex(lookup);
      return lookup;
    } on FirebaseException catch (err) {
      if (err.code == 'permission-denied') return null;
      rethrow;
    }
  }

  Future<void> syncInviteCodeIndex(InviteLookup lookup) async {
    if (lookup.inviteCode.length != 6) return;
    await _inviteIndex.doc(lookup.inviteCode).set({
      'groupId': lookup.groupId,
      'groupName': lookup.groupName,
      'adminUid': lookup.adminUid,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<bool> isGroupMember(String uid, String groupId) async {
    final snap = await _members.doc(familyMemberDocId(uid, groupId)).get();
    if (snap.exists) return true;
    // People from a connected family are only on the group's own list.
    try {
      final group = await getGroup(groupId);
      return group?.memberUids.contains(uid) ?? false;
    } on FirebaseException catch (e) {
      // Outsiders may not open the group at all.
      if (e.code == 'permission-denied') return false;
      rethrow;
    }
  }

  Future<int> getMinorAgeThreshold() async {
    try {
      final snap = await _db.collection('appConfig').doc('global').get();
      final value = (snap.data()?['minorAgeThreshold'] as num?)?.toInt();
      if (value != null && value > 0) return value;
    } catch (_) {
      // Fall back to default when config is unavailable.
    }
    return defaultMinorAgeThreshold;
  }

  Future<JoinGroupResult> joinFamilyGroup({
    required InviteLookup group,
    required UserModel user,
    required Relationship relationship,
  }) async {
    if (relationship == Relationship.admin) {
      throw Exception(l10n.pleaseChooseYourRelationshipToThis);
    }

    if (await isGroupMember(user.uid, group.groupId)) {
      throw Exception(l10n.youreAlreadyInThisFamily);
    }

    final threshold = await getMinorAgeThreshold();
    if (isUserMinor(user, threshold: threshold)) {
      if (user.dateOfBirth == null || user.dateOfBirth!.isEmpty) {
        throw Exception(
          l10n.pleaseAddYourDateOfBirth,
        );
      }
      await submitMinorJoinRequest(
        user: user,
        groupId: group.groupId,
        groupName: group.groupName,
        relationship: relationship,
      );
      return JoinGroupResult.pendingApproval;
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final batch = _db.batch();
    batch.update(_groups.doc(group.groupId), {
      'memberUids': FieldValue.arrayUnion([user.uid]),
    });
    batch.set(_members.doc(familyMemberDocId(user.uid, group.groupId)), {
      'uid': user.uid,
      'groupId': group.groupId,
      'displayName': user.displayName.isEmpty ? 'Me' : user.displayName,
      'phone': user.phone,
      'photoURL': user.photoURL,
      'relationship': relationship.key,
      'role': 'member',
      'relationshipPending': false,
      'joinedAt': now,
      // The security rules check this against the group's current code.
      'inviteCode': group.inviteCode,
    });
    await batch.commit();
    return JoinGroupResult.joined;
  }

  Future<void> submitMinorJoinRequest({
    required UserModel user,
    required String groupId,
    required String groupName,
    required Relationship relationship,
  }) async {
    final existing = await _db
        .collection('minorJoinRequests')
        .where('userUid', isEqualTo: user.uid)
        .where('groupId', isEqualTo: groupId)
        .where('status', isEqualTo: 'pending')
        .limit(1)
        .get();
    if (existing.docs.isNotEmpty) {
      throw Exception(l10n.youveAlreadyAskedToJoinThis);
    }

    await _db.collection('minorJoinRequests').add({
      'userUid': user.uid,
      'userName': user.displayName,
      'userEmail': user.email,
      'dateOfBirth': user.dateOfBirth ?? '',
      'groupId': groupId,
      'groupName': groupName,
      'relationship': relationship.key,
      'requestedAt': DateTime.now().millisecondsSinceEpoch,
      'status': 'pending',
    });
  }

  Future<void> createConnectRequest({
    required FamilyGroupModel fromGroup,
    required String targetInviteCode,
    required UserModel requester,
  }) async {
    if (fromGroup.adminUid != requester.uid) {
      throw Exception(l10n.onlyYourFamilyAdminCanLink);
    }

    final target = await findGroupByInviteCode(targetInviteCode);
    if (target == null) {
      throw Exception(l10n.weCouldntFindThatCodePlease);
    }
    if (target.groupId == fromGroup.id) {
      throw Exception(l10n.thatsYourOwnFamilysCodeAsk);
    }

    final requestId = '${fromGroup.id}_${target.groupId}';
    final existing = await _connectRequests.doc(requestId).get();
    if (existing.exists) {
      final status = existing.data()?['status'];
      if (status == 'pending') {
        throw Exception(l10n.youveAlreadyAskedToLinkWith);
      }
      if (status == 'accepted') {
        throw Exception(l10n.theseFamiliesAreAlreadyLinked);
      }
    }

    await _connectRequests.doc(requestId).set({
      'fromGroupId': fromGroup.id,
      'fromGroupName': fromGroup.name,
      'toGroupId': target.groupId,
      'toGroupName': target.groupName,
      'targetInviteCode': normalizeInviteCode(targetInviteCode),
      'requestedByUid': requester.uid,
      'requestedByName': requester.displayName,
      'status': 'pending',
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }

  Future<void> respondToConnectRequest({
    required ConnectRequestModel request,
    required ConnectRequestStatus action,
    required String reviewerUid,
  }) async {
    final fromRef = _groups.doc(request.fromGroupId);
    final toRef = _groups.doc(request.toGroupId);

    final batch = _db.batch();
    batch.update(_connectRequests.doc(request.id), {
      'status': action == ConnectRequestStatus.accepted ? 'accepted' : 'rejected',
      'reviewedByUid': reviewerUid,
      'reviewedAt': DateTime.now().millisecondsSinceEpoch,
    });

    if (action == ConnectRequestStatus.accepted) {
      // Only read the groups when needed: an admin cannot see the other
      // family, and rejecting a request must still work.
      final fromSnap = await fromRef.get();
      final toSnap = await toRef.get();
      if (!fromSnap.exists || !toSnap.exists) {
        throw Exception(l10n.oneOrBothFamilyGroupsNo);
      }
      final fromMembers = List<String>.from(fromSnap.data()?['memberUids'] as List? ?? []);
      final toMembers = List<String>.from(toSnap.data()?['memberUids'] as List? ?? []);
      batch.update(fromRef, {
        'connectedGroupIds': FieldValue.arrayUnion([request.toGroupId]),
        'memberUids': FieldValue.arrayUnion(toMembers),
      });
      batch.update(toRef, {
        'connectedGroupIds': FieldValue.arrayUnion([request.fromGroupId]),
        'memberUids': FieldValue.arrayUnion(fromMembers),
      });
    }

    await batch.commit();
  }

  Stream<List<MomentModel>> watchMoments(String groupId) {
    return _moments
        .where('groupId', isEqualTo: groupId)
        .orderBy('createdAt', descending: true)
        .limit(100)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => MomentModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Future<void> addMoment(MomentModel moment) {
    return _moments.doc(moment.id).set(moment.toFirestore());
  }

  /// Calls this person received and calls they made, newest first.
  Stream<List<CallSessionModel>> watchCallHistory(String uid) {
    Stream<List<CallSessionModel>> watch(Query<Map<String, dynamic>> query) =>
        query.snapshots().map((snap) => snap.docs
            .map((d) => CallSessionModel.fromFirestore(d.data(), d.id))
            .toList());

    return mergeCallHistory(
      watch(_calls
          .where('receiverUids', arrayContains: uid)
          .orderBy('startedAt', descending: true)
          .limit(50)),
      // Unsorted on purpose: sorting here needs a new database index, and
      // Recent would show nothing until that was deployed.
      watch(_calls.where('callerUid', isEqualTo: uid)),
    );
  }

  Stream<List<CallSessionModel>> watchIncomingCalls(String uid) {
    return _calls.where('receiverUid', isEqualTo: uid).snapshots().map((snap) {
      final now = DateTime.now().millisecondsSinceEpoch;
      final all = snap.docs
          .map((d) => CallSessionModel.fromFirestore(d.data(), d.id))
          .toList();
      final calls = all
          .where((call) => isFreshIncomingCall(call, uid, nowMs: now))
          .toList()
        ..sort((a, b) => b.startedAt.compareTo(a.startedAt));
      final ringing =
          all.where((c) => c.status == CallSessionStatus.ringing).toList();
      if (ringing.isNotEmpty) {
        // ignore: avoid_print
        print('[IncomingCalls] uid=$uid ringing=${ringing.length} '
            'fresh=${calls.length} '
            'ageMs=${ringing.map((c) => now - c.startedAt).toList()}');
      }
      return calls;
    });
  }

  Future<String> createCallSession(CallSessionModel session) async {
    await _calls.doc(session.id).set(session.toFirestore());
    return session.id;
  }

  Future<void> updateCallSession(
    String callId,
    Map<String, dynamic> patch,
  ) {
    return _calls.doc(callId).update(patch);
  }

  Stream<CallSessionModel?> watchCallSession(String callId) {
    return _calls.doc(callId).snapshots().map((snap) {
      if (!snap.exists) return null;
      return CallSessionModel.fromFirestore(snap.data()!, snap.id);
    });
  }

  Stream<List<AlbumModel>> watchAlbums(String groupId) {
    return _albums
        .where('groupId', isEqualTo: groupId)
        .orderBy('createdAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => AlbumModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Future<AlbumModel?> getAlbum(String albumId) async {
    final snap = await _albums.doc(albumId).get();
    if (!snap.exists) return null;
    return AlbumModel.fromFirestore(snap.data()!, snap.id);
  }

  Stream<List<MediaModel>> watchAlbumMedia(String albumId) {
    return _media
        .where('albumId', isEqualTo: albumId)
        .orderBy('uploadedAt', descending: true)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => MediaModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Future<String> createAlbum({
    required String groupId,
    required String name,
    required UserModel user,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw Exception(l10n.pleaseGiveTheAlbumAName);
    refuseOffensiveText([trimmed]);

    final existing = await _albums.where('groupId', isEqualTo: groupId).get();
    final taken = existing.docs.any(
      (doc) => (doc.data()['name'] as String? ?? '').trim().toLowerCase() == trimmed.toLowerCase(),
    );
    if (taken) {
      throw Exception(l10n.anAlbumNamedAlreadyExistsIn(trimmed));
    }

    final doc = await _albums.add({
      'groupId': groupId,
      'name': trimmed,
      'description': '',
      'coverUrl': '',
      'createdByUid': user.uid,
      'createdByName': user.displayName.isEmpty ? 'You' : user.displayName,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
      'mediaCount': 0,
    });
    return doc.id;
  }

  Future<void> addAlbumMedia({
    required AlbumModel album,
    required UserModel user,
    required String url,
    required String type,
    String caption = '',
  }) async {
    refuseOffensiveText([caption]);
    await _media.add({
      'albumId': album.id,
      'groupId': album.groupId,
      'uploaderUid': user.uid,
      'uploaderName': user.displayName.isEmpty ? 'You' : user.displayName,
      'type': type,
      'url': url,
      // A video file cannot be shown as a picture.
      'thumbnailUrl': type == 'photo' ? url : '',
      'caption': caption.trim(),
      'uploadedAt': DateTime.now().millisecondsSinceEpoch,
      'flagged': false,
    });

    final updates = <String, dynamic>{
      'mediaCount': FieldValue.increment(1),
    };
    if (album.coverUrl.isEmpty && type == 'photo') {
      updates['coverUrl'] = url;
    }
    await _albums.doc(album.id).update(updates);
  }

  Future<void> deleteAlbum(AlbumModel album) async {
    final media = await _media.where('albumId', isEqualTo: album.id).get();
    final batch = _db.batch();
    for (final item in media.docs) {
      batch.delete(item.reference);
    }
    batch.delete(_albums.doc(album.id));
    await batch.commit();
  }

  Stream<List<ConnectRequestModel>> watchConnectRequests(String groupId) {
    return _connectRequests
        .where('toGroupId', isEqualTo: groupId)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => ConnectRequestModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Stream<List<ConversationModel>> watchConversations(String uid) {
    return _conversations
        .where('participantUids', arrayContains: uid)
        .snapshots()
        .map((snap) {
      final conversations = snap.docs
          .map((d) => ConversationModel.fromFirestore(d.data(), d.id))
          .toList();
      conversations.sort((a, b) => b.lastMessageAt.compareTo(a.lastMessageAt));
      return conversations;
    });
  }

  Stream<List<ChatMessageModel>> watchMessages(String conversationId) {
    return _conversations
        .doc(conversationId)
        .collection('messages')
        .orderBy('createdAt')
        .limitToLast(100)
        .snapshots()
        .map((snap) => snap.docs
            .map(
              (d) => ChatMessageModel.fromFirestore(
                d.data(),
                d.id,
                conversationId: conversationId,
              ),
            )
            .toList());
  }

  /// Sends one of the ready-made messages, for someone who can't type now.
  Future<void> sendQuickReply({
    required String uid,
    required String toUid,
    required String toName,
    required String groupId,
    required String message,
  }) async {
    final me = await getUser(uid);
    await sendDirectMessage(
      senderUid: uid,
      senderName: me?.displayName ?? 'Family member',
      senderPhoto: me?.photoURL ?? '',
      recipientUid: toUid,
      recipientName: toName,
      groupId: groupId,
      text: message,
    );
  }

  Future<void> sendDirectMessage({
    required String senderUid,
    required String senderName,
    required String senderPhoto,
    required String recipientUid,
    required String recipientName,
    String? recipientPhoto,
    required String groupId,
    String text = '',
    ChatMessageType type = ChatMessageType.text,
    String url = '',
    String thumbnailUrl = '',
    int duration = 0,
    ChatReplyTo? replyTo,
    String? messageId,
  }) async {
    final trimmed = text.trim();
    if (type == ChatMessageType.text && trimmed.isEmpty) {
      throw Exception(l10n.typeAMessageBeforeSending);
    }
    if (type != ChatMessageType.text && url.isEmpty) {
      throw Exception(l10n.weCouldntSendThatPleaseTry);
    }
    if (trimmed.length > maxChatMessageLength) {
      throw Exception(
        l10n.messagesCanBeAtMostCharacters(maxChatMessageLength),
      );
    }
    refuseOffensiveText([trimmed]);
    if (senderUid == recipientUid) {
      throw Exception(l10n.youCannotMessageYourself);
    }
    if (!await isGroupMember(senderUid, groupId)) {
      throw Exception(l10n.joinAFamilyFirstThenYou);
    }
    if (!await isGroupMember(recipientUid, groupId)) {
      throw Exception(l10n.youCanOnlyMessagePeopleIn);
    }

    // A picture saved as text would make every chat list slow to load.
    senderPhoto = linkablePhoto(senderPhoto);
    recipientPhoto = recipientPhoto == null ? null : linkablePhoto(recipientPhoto);

    final conversationId = conversationIdFor(senderUid, recipientUid);
    final convRef = _conversations.doc(conversationId);
    final existing = await convRef.get();
    final now = DateTime.now().millisecondsSinceEpoch;
    final messageRef = messageId == null || messageId.isEmpty
        ? convRef.collection('messages').doc()
        : convRef.collection('messages').doc(messageId);
    final participantUids = [senderUid, recipientUid]..sort();
    final preview = ChatMessageModel(
      id: messageRef.id,
      conversationId: conversationId,
      senderUid: senderUid,
      recipientUid: recipientUid,
      type: type,
      text: trimmed,
      url: url,
      thumbnailUrl: thumbnailUrl,
      duration: duration,
      replyTo: replyTo,
      createdAt: now,
      read: false,
    ).previewText;

    if (!existing.exists) {
      await convRef.set({
        'participantUids': participantUids,
        'groupId': groupId,
        'participantNames': {
          senderUid: senderName,
          recipientUid: recipientName,
        },
        'participantPhotos': {
          senderUid: senderPhoto,
          recipientUid: recipientPhoto ?? '',
        },
        'lastMessageText': preview,
        'lastSenderUid': senderUid,
        'lastMessageAt': now,
        'unreadCounts': {
          senderUid: 0,
          recipientUid: 0,
        },
        'archivedBy': {
          senderUid: false,
          recipientUid: false,
        },
        'createdAt': now,
      });
    }

    final payload = <String, dynamic>{
      'senderUid': senderUid,
      'recipientUid': recipientUid,
      'type': chatMessageTypeToString(type),
      'text': trimmed,
      'createdAt': now,
      'read': false,
      'reactions': <String, dynamic>{},
      'readBy': <String>[],
    };
    if (url.isNotEmpty) payload['url'] = url;
    if (thumbnailUrl.isNotEmpty) payload['thumbnailUrl'] = thumbnailUrl;
    if (duration > 0) payload['duration'] = duration;
    if (replyTo != null && replyTo.isValid) payload['replyTo'] = replyTo.toMap();

    final batch = _db.batch();
    batch.set(messageRef, payload);
    batch.set(
      convRef,
      {
        // set() does not treat dots as paths, so these have to be nested maps.
        'participantNames': {senderUid: senderName, recipientUid: recipientName},
        'participantPhotos': {
          senderUid: senderPhoto,
          if (recipientPhoto != null) recipientUid: recipientPhoto,
        },
        'lastMessageText': preview,
        'lastSenderUid': senderUid,
        'lastMessageAt': now,
        'unreadCounts': {recipientUid: FieldValue.increment(1), senderUid: 0},
        'archivedBy': {senderUid: false},
      },
      SetOptions(merge: true),
    );
    await batch.commit();
  }

  Future<void> setConversationArchived({
    required String conversationId,
    required String uid,
    required bool archived,
  }) async {
    await _conversations.doc(conversationId).update({'archivedBy.$uid': archived});
  }

  Future<void> toggleMessageReaction({
    required String conversationId,
    required String messageId,
    required String emoji,
    required String uid,
  }) async {
    final ref =
        _conversations.doc(conversationId).collection('messages').doc(messageId);
    final snap = await ref.get();
    if (!snap.exists) return;
    final data = snap.data()!;
    final raw = data['reactions'];
    final reactions = <String, List<String>>{};
    if (raw is Map) {
      raw.forEach((key, value) {
        if (value is List) {
          reactions[key.toString()] = value.map((e) => e.toString()).toList();
        }
      });
    }
    final list = List<String>.from(reactions[emoji] ?? const []);
    if (list.contains(uid)) {
      list.remove(uid);
    } else {
      list.add(uid);
    }
    if (list.isEmpty) {
      reactions.remove(emoji);
    } else {
      reactions[emoji] = list;
    }
    await ref.update({'reactions': reactions});
  }

  Future<List<ChatMessageModel>> searchMessagesInConversation(
    String conversationId, {
    int limit = 200,
  }) async {
    final snap = await _conversations
        .doc(conversationId)
        .collection('messages')
        .orderBy('createdAt', descending: true)
        .limit(limit)
        .get();
    return snap.docs
        .map(
          (d) => ChatMessageModel.fromFirestore(
            d.data(),
            d.id,
            conversationId: conversationId,
          ),
        )
        .toList();
  }

  Future<void> markConversationRead({
    required String conversationId,
    required String uid,
    required List<ChatMessageModel> messages,
  }) async {
    final convRef = _conversations.doc(conversationId);
    final snap = await convRef.get();
    if (!snap.exists) return;

    final unread = messages
        .where((m) => m.recipientUid == uid && !m.read)
        .take(400)
        .toList();
    final currentUnread =
        (snap.data()?['unreadCounts'] as Map?)?[uid] as num? ?? 0;

    if (unread.isEmpty && currentUnread == 0) return;

    final batch = _db.batch();
    for (final message in unread) {
      batch.update(
        convRef.collection('messages').doc(message.id),
        {
          'read': true,
          'readBy': FieldValue.arrayUnion([uid]),
        },
      );
    }
    batch.update(convRef, {'unreadCounts.$uid': 0});
    await batch.commit();
  }

  Stream<List<DoorbellEventModel>> watchDoorbellEvents(String groupId) {
    return _doorbellEvents.where('groupId', isEqualTo: groupId).snapshots().map((snap) {
      final events = snap.docs
          .map((d) => DoorbellEventModel.fromFirestore(d.data(), d.id))
          .toList();
      events.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      if (events.length > 50) return events.take(50).toList();
      return events;
    });
  }

  Stream<DoorbellEventModel?> watchDoorbellEvent(String eventId) {
    return _doorbellEvents.doc(eventId).snapshots().map((snap) {
      if (!snap.exists) return null;
      return DoorbellEventModel.fromFirestore(snap.data()!, snap.id);
    });
  }

  Future<String> ringDoorbell({
    required String groupId,
    required String groupName,
    required String ringerUid,
    required String ringerName,
  }) async {
    if (!await isGroupMember(ringerUid, groupId)) {
      throw Exception(l10n.joinAFamilyFirstThenYouCan);
    }

    final now = DateTime.now().millisecondsSinceEpoch;
    final existing = await _doorbellEvents.where('groupId', isEqualTo: groupId).get();
    final batch = _db.batch();

    for (final doc in existing.docs) {
      final event = DoorbellEventModel.fromFirestore(doc.data(), doc.id);
      if (event.status == DoorbellStatus.ringing &&
          now - event.createdAt > doorbellRingTimeoutMs) {
        batch.update(doc.reference, {
          'status': doorbellStatusToString(DoorbellStatus.expired),
        });
      }
    }

    final mine = existing.docs
        .map((d) => DoorbellEventModel.fromFirestore(d.data(), d.id))
        .where((e) => e.ringerUid == ringerUid)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (mine.isNotEmpty) {
      final last = mine.first;
      if (last.status == DoorbellStatus.ringing &&
          now - last.createdAt <= doorbellCooldownMs) {
        throw Exception(l10n.theDoorbellWasJustRungPlease);
      }
    }

    final docRef = _doorbellEvents.doc();
    batch.set(docRef, {
      'groupId': groupId,
      'groupName': groupName,
      'ringerUid': ringerUid,
      'ringerName': ringerName.trim().isEmpty ? 'Family member' : ringerName.trim(),
      'createdAt': now,
      'status': doorbellStatusToString(DoorbellStatus.ringing),
    });
    await batch.commit();
    return docRef.id;
  }

  /// Tells the person who rang that [displayName] is [coming] now, or later.
  /// The first person who comes answers the bell for everyone. Returns false when
  /// it was no longer ringing.
  Future<bool> answerDoorbell({
    required String eventId,
    required String uid,
    required String displayName,
    required bool coming,
  }) {
    final ref = _doorbellEvents.doc(eventId);
    return _db.runTransaction(
      (transaction) async {
        final data = (await transaction.get(ref)).data();
        if (data == null ||
            data['status'] != doorbellStatusToString(DoorbellStatus.ringing)) {
          return false;
        }
        transaction.update(ref, {
          if (coming) 'status': doorbellStatusToString(DoorbellStatus.acknowledged),
          'acknowledgedByUid': uid,
          'acknowledgedByName':
              displayName.trim().isEmpty ? 'Family member' : displayName.trim(),
          'acknowledgedAt': DateTime.now().millisecondsSinceEpoch,
        });
        return true;
      },
      timeout: const Duration(seconds: 10),
    );
  }

  Future<void> dismissDoorbell(String eventId) async {
    await _doorbellEvents.doc(eventId).update({
      'status': doorbellStatusToString(DoorbellStatus.dismissed),
    });
  }

  Stream<List<AnnouncementModel>> watchAnnouncementsForGroups(
    List<String> groupIds,
  ) {
    final ids = groupIds.where((id) => id.isNotEmpty).toSet().toList();
    if (ids.isEmpty) return Stream.value(const []);

    final query = ids.length == 1
        ? _announcements.where('groupId', isEqualTo: ids.first)
        : _announcements.where('groupId', whereIn: ids.take(10).toList());

    return query.snapshots().map((snap) {
      final items = snap.docs
          .map((d) => AnnouncementModel.fromFirestore(d.data(), d.id))
          .toList();
      items.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return items;
    });
  }

  /// The newest news that families chose to share with everyone.
  Stream<List<AnnouncementModel>> watchPublicAnnouncements() => _announcements
      .where('visibility', isEqualTo: 'everyone')
      .orderBy('createdAt', descending: true)
      .limit(50)
      .snapshots()
      .map((snap) =>
          [for (final d in snap.docs) AnnouncementModel.fromFirestore(d.data(), d.id)]);

  Stream<AnnouncementModel?> watchAnnouncement(String announcementId) {
    return _announcements.doc(announcementId).snapshots().map((snap) {
      if (!snap.exists) return null;
      return AnnouncementModel.fromFirestore(snap.data()!, snap.id);
    });
  }

  Future<String> createAnnouncement(AnnouncementModel announcement) async {
    if (!await isGroupMember(announcement.authorUid, announcement.groupId)) {
      throw Exception(l10n.joinThisFamilyToAddNews);
    }
    final title = announcement.title.trim();
    if (title.isEmpty) {
      throw Exception(l10n.pleaseAddATitle);
    }
    refuseOffensiveText([
      title,
      announcement.body,
      announcement.customTitle ?? '',
      ...?announcement.eventDetails?.toMap().values.whereType<String>(),
    ]);
    final ref = announcement.id.isEmpty
        ? _announcements.doc()
        : _announcements.doc(announcement.id);
    await ref.set(announcement.toFirestore());
    return ref.id;
  }

  Future<String> shareAnnouncement({
    required AnnouncementModel source,
    required FamilyGroupModel intoGroup,
    required String uid,
    required String displayName,
  }) async {
    if (source.groupId == intoGroup.id) {
      throw Exception(l10n.thisIsAlreadyInYourFamilys);
    }
    if (!await isGroupMember(uid, intoGroup.id)) {
      throw Exception(l10n.joinAFamilyFirstThenYouCanShare);
    }

    final originId = source.originId;
    final existing = await _announcements
        .where('groupId', isEqualTo: intoGroup.id)
        .get();
    final alreadyShared = existing.docs.any((doc) {
      final item = AnnouncementModel.fromFirestore(doc.data(), doc.id);
      return item.originId == originId;
    });
    if (alreadyShared) {
      throw Exception(l10n.thisIsAlreadyInYourFamilys);
    }

    final copy = AnnouncementModel(
      id: '',
      groupId: intoGroup.id,
      groupName: intoGroup.name,
      authorUid: uid,
      authorName: displayName.trim().isEmpty ? 'Family member' : displayName.trim(),
      title: source.title,
      body: source.body,
      category: source.category,
      customTitle: source.customTitle,
      eventDetails: source.eventDetails,
      pinned: true,
      media: source.media,
      createdAt: DateTime.now().millisecondsSinceEpoch,
      originAnnouncementId: originId,
      sharedFromGroupId: source.groupId,
      sharedFromGroupName: source.groupName,
    );
    return createAnnouncement(copy);
  }

  Stream<List<AnnouncementRsvp>> watchAnnouncementRsvps(String announcementId) {
    if (announcementId.isEmpty) return Stream.value(const []);
    return _announcements
        .doc(announcementId)
        .collection('rsvps')
        .snapshots()
        .map((snap) {
      final items = snap.docs
          .map((d) => AnnouncementRsvp.fromFirestore(d.data(), d.id))
          .toList();
      items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return items;
    });
  }

  Future<void> upsertAnnouncementRsvp({
    required String announcementId,
    required AnnouncementRsvp rsvp,
  }) async {
    if (announcementId.isEmpty || rsvp.uid.isEmpty) {
      throw Exception(l10n.weCouldntSaveYourAnswerPlease);
    }
    final announcement = await _announcements.doc(announcementId).get();
    if (!announcement.exists) {
      throw Exception(l10n.thisNewsIsNoLongerAvailable);
    }
    final data = announcement.data()!;
    final groupId = data['groupId'] as String? ?? '';
    if (!await isGroupMember(rsvp.uid, groupId)) {
      throw Exception(l10n.joinThisFamilyToAnswer);
    }
    await _announcements
        .doc(announcementId)
        .collection('rsvps')
        .doc(rsvp.uid)
        .set(rsvp.toFirestore());
  }
}

final firestoreServiceProvider = Provider<FirestoreService>((ref) {
  return FirestoreService(FirebaseFirestore.instance);
});
