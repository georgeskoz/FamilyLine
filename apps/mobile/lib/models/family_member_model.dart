/// The headings people are grouped under, and the order a family call follows.
enum RelationshipCategory {
  admin,
  spouse,
  parent,
  child,
  sibling,
  grandparent,
  grandchild,
  uncleAunt,
  cousin,
  nieceNephew,
  inLaw,
  godfamily,
  other,
}

/// How someone is related to a family. The names saved in Firestore, and the
/// list itself, match `Relationship` in `packages/shared`: change both together.
enum Relationship {
  admin('admin', RelationshipCategory.admin),
  husband('husband', RelationshipCategory.spouse),
  wife('wife', RelationshipCategory.spouse),
  partner('partner', RelationshipCategory.spouse),
  mother('mother', RelationshipCategory.parent),
  father('father', RelationshipCategory.parent),
  stepmother('stepmother', RelationshipCategory.parent),
  stepfather('stepfather', RelationshipCategory.parent),
  guardian('guardian', RelationshipCategory.parent),
  daughter('daughter', RelationshipCategory.child),
  son('son', RelationshipCategory.child),
  stepdaughter('stepdaughter', RelationshipCategory.child),
  stepson('stepson', RelationshipCategory.child),
  sister('sister', RelationshipCategory.sibling),
  brother('brother', RelationshipCategory.sibling),
  halfSister('half_sister', RelationshipCategory.sibling),
  halfBrother('half_brother', RelationshipCategory.sibling),
  stepsister('stepsister', RelationshipCategory.sibling),
  stepbrother('stepbrother', RelationshipCategory.sibling),
  grandmother('grandmother', RelationshipCategory.grandparent),
  grandfather('grandfather', RelationshipCategory.grandparent),
  greatGrandmother('great_grandmother', RelationshipCategory.grandparent),
  greatGrandfather('great_grandfather', RelationshipCategory.grandparent),
  granddaughter('granddaughter', RelationshipCategory.grandchild),
  grandson('grandson', RelationshipCategory.grandchild),
  greatGranddaughter('great_granddaughter', RelationshipCategory.grandchild),
  greatGrandson('great_grandson', RelationshipCategory.grandchild),
  aunt('aunt', RelationshipCategory.uncleAunt),
  uncle('uncle', RelationshipCategory.uncleAunt),
  greatAunt('great_aunt', RelationshipCategory.uncleAunt),
  greatUncle('great_uncle', RelationshipCategory.uncleAunt),
  cousin('cousin', RelationshipCategory.cousin),
  niece('niece', RelationshipCategory.nieceNephew),
  nephew('nephew', RelationshipCategory.nieceNephew),
  motherInLaw('mother_in_law', RelationshipCategory.inLaw),
  fatherInLaw('father_in_law', RelationshipCategory.inLaw),
  daughterInLaw('daughter_in_law', RelationshipCategory.inLaw),
  sonInLaw('son_in_law', RelationshipCategory.inLaw),
  sisterInLaw('sister_in_law', RelationshipCategory.inLaw),
  brotherInLaw('brother_in_law', RelationshipCategory.inLaw),
  godmother('godmother', RelationshipCategory.godfamily),
  godfather('godfather', RelationshipCategory.godfamily),
  goddaughter('goddaughter', RelationshipCategory.godfamily),
  godson('godson', RelationshipCategory.godfamily),
  other('other', RelationshipCategory.other),
  familyFriend('family_friend', RelationshipCategory.other),

  // From before the list named each one. People keep these until they choose
  // again, but nobody new is offered them.
  parent('parent', RelationshipCategory.parent, offered: false),
  sibling('sibling', RelationshipCategory.sibling, offered: false),
  uncleAunt('uncle_aunt', RelationshipCategory.uncleAunt, offered: false),
  nieceNephew('niece_nephew', RelationshipCategory.nieceNephew, offered: false),
  inLaw('in_law', RelationshipCategory.inLaw, offered: false);

  const Relationship(this.key, this.category, {this.offered = true});

  /// What Firestore stores.
  final String key;
  final RelationshipCategory category;
  final bool offered;

  /// A newer app may save one this version does not know.
  static Relationship fromKey(String? key) =>
      values.firstWhere((rel) => rel.key == key, orElse: () => other);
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
      relationship: Relationship.fromKey(data['relationship'] as String?),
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
        'relationship': relationship.key,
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
