import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/constants.dart';
import '../models/call_session_model.dart';
import '../models/connect_request_model.dart';
import '../models/family_group_model.dart';
import '../models/family_member_model.dart';
import '../models/moment_model.dart';
import '../models/user_model.dart';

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

  Future<void> updateUser(String uid, Map<String, dynamic> patch) {
    return _users.doc(uid).update(patch);
  }

  Stream<List<FamilyGroupModel>> watchGroupsForUser(String uid) {
    return _groups
        .where('memberUids', arrayContains: uid)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => FamilyGroupModel.fromFirestore(d.data(), d.id))
            .where((g) => g.archived != true)
            .toList());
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
      'relationship': _relationshipString(relationship),
      'relationshipPending': false,
    });
  }

  String _relationshipString(Relationship rel) {
    switch (rel) {
      case Relationship.admin:
        return 'admin';
      case Relationship.parent:
        return 'parent';
      case Relationship.sibling:
        return 'sibling';
      case Relationship.uncleAunt:
        return 'uncle_aunt';
      case Relationship.cousin:
        return 'cousin';
      case Relationship.nieceNephew:
        return 'niece_nephew';
      case Relationship.inLaw:
        return 'in_law';
    }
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

  Stream<List<CallSessionModel>> watchCallHistory(String uid) {
    return _calls
        .where('receiverUids', arrayContains: uid)
        .orderBy('startedAt', descending: true)
        .limit(50)
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CallSessionModel.fromFirestore(d.data(), d.id))
            .toList());
  }

  Stream<List<CallSessionModel>> watchIncomingCalls(String uid) {
    return _calls
        .where('receiverUid', isEqualTo: uid)
        .where('status', isEqualTo: 'ringing')
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => CallSessionModel.fromFirestore(d.data(), d.id))
            .toList());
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

  Stream<List<ConnectRequestModel>> watchConnectRequests(String groupId) {
    return _connectRequests
        .where('toGroupId', isEqualTo: groupId)
        .where('status', isEqualTo: 'pending')
        .snapshots()
        .map((snap) => snap.docs
            .map((d) => ConnectRequestModel.fromFirestore(d.data(), d.id))
            .toList());
  }
}

final firestoreServiceProvider = Provider<FirestoreService>((ref) {
  return FirestoreService(FirebaseFirestore.instance);
});
