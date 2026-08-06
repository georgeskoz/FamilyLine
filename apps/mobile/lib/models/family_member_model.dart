enum Relationship {
  admin,
  parent,
  sibling,
  uncleAunt,
  cousin,
  nieceNephew,
  inLaw,
}

enum FamilyGroupRole { admin, member }

class FamilyMemberModel {
  const FamilyMemberModel({
    required this.id,
    required this.groupId,
    required this.uid,
    required this.displayName,
    required this.relationship,
    this.role,
    this.relationshipPending,
    this.phone,
    this.photoURL,
    this.joinedAt,
  });

  final String id;
  final String groupId;
  final String uid;
  final String displayName;
  final Relationship relationship;
  final FamilyGroupRole? role;
  final bool? relationshipPending;
  final String? phone;
  final String? photoURL;
  final int? joinedAt;

  factory FamilyMemberModel.fromFirestore(Map<String, dynamic> data, String id) {
    return FamilyMemberModel(
      id: id,
      groupId: data['groupId'] as String? ?? '',
      uid: data['uid'] as String? ?? '',
      displayName: data['displayName'] as String? ?? '',
      relationship: _parseRelationship(data['relationship'] as String?),
      role: _parseRole(data['role'] as String?),
      relationshipPending: data['relationshipPending'] as bool?,
      phone: data['phone'] as String?,
      photoURL: data['photoURL'] as String?,
      joinedAt: (data['joinedAt'] as num?)?.toInt(),
    );
  }

  Map<String, dynamic> toFirestore() => {
        'groupId': groupId,
        'uid': uid,
        'displayName': displayName,
        'relationship': _relationshipToString(relationship),
        if (role != null) 'role': role!.name,
        if (relationshipPending != null)
          'relationshipPending': relationshipPending,
        if (phone != null) 'phone': phone,
        if (photoURL != null) 'photoURL': photoURL,
        if (joinedAt != null) 'joinedAt': joinedAt,
      };

  FamilyGroupRole resolveRole(String groupAdminUid) {
    if (role == FamilyGroupRole.admin || role == FamilyGroupRole.member) {
      return role!;
    }
    return uid == groupAdminUid ? FamilyGroupRole.admin : FamilyGroupRole.member;
  }

  static Relationship _parseRelationship(String? value) {
    switch (value) {
      case 'admin':
        return Relationship.admin;
      case 'parent':
        return Relationship.parent;
      case 'sibling':
        return Relationship.sibling;
      case 'uncle_aunt':
        return Relationship.uncleAunt;
      case 'cousin':
        return Relationship.cousin;
      case 'niece_nephew':
        return Relationship.nieceNephew;
      case 'in_law':
        return Relationship.inLaw;
      default:
        return Relationship.sibling;
    }
  }

  static String _relationshipToString(Relationship rel) {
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

  static FamilyGroupRole? _parseRole(String? value) {
    switch (value) {
      case 'admin':
        return FamilyGroupRole.admin;
      case 'member':
        return FamilyGroupRole.member;
      default:
        return null;
    }
  }
}
