enum UserRole { member, admin, superAdmin }

enum UserStatus { active, suspended }

class UserModel {
  const UserModel({
    required this.uid,
    required this.displayName,
    required this.phone,
    required this.email,
    required this.photoURL,
    required this.role,
    required this.createdAt,
    this.dateOfBirth,
    this.isMinor,
    this.status,
    this.suspended,
    this.notificationsEnabled,
    this.directoryNumber = '',
    this.acceptedTerms,
    this.blockedPeople = const {},
    this.hiddenContent = const {},
  });

  final String uid;
  final String displayName;
  final String phone;
  final String email;
  final String photoURL;
  final UserRole role;
  final int createdAt;
  final String? dateOfBirth;
  final bool? isMinor;
  final UserStatus? status;
  final bool? suspended;
  final bool? notificationsEnabled;

  /// The number people outside the family can find them by, if any.
  final String directoryNumber;

  /// Which terms they agreed to: a `termsVersion`.
  final String? acceptedTerms;

  /// The people this person blocked: their uid and the name they had then.
  final Map<String, String> blockedPeople;

  /// Things this person reported, which they should not have to see again.
  final Set<String> hiddenContent;

  bool get isPaused => suspended == true || status == UserStatus.suspended;

  factory UserModel.fromFirestore(Map<String, dynamic> data, String id) {
    return UserModel(
      uid: id,
      displayName: data['displayName'] as String? ?? '',
      phone: data['phone'] as String? ?? '',
      email: data['email'] as String? ?? '',
      photoURL: data['photoURL'] as String? ?? '',
      role: _parseUserRole(data['role'] as String?),
      createdAt: (data['createdAt'] as num?)?.toInt() ?? 0,
      dateOfBirth: data['dateOfBirth'] as String?,
      isMinor: data['isMinor'] as bool?,
      directoryNumber: data['directoryNumber'] as String? ?? '',
      acceptedTerms: data['acceptedTerms'] as String?,
      blockedPeople: {
        for (final entry in (data['blockedPeople'] as Map? ?? const {}).entries)
          entry.key.toString(): entry.value.toString(),
      },
      hiddenContent: {
        for (final id in data['hiddenContent'] as List? ?? const []) id.toString(),
      },
      status: _parseUserStatus(data['status'] as String?),
      suspended: data['suspended'] as bool?,
      notificationsEnabled: data['notificationsEnabled'] as bool?,
    );
  }

  Map<String, dynamic> toFirestore() => {
        'displayName': displayName,
        'phone': phone,
        'email': email,
        'photoURL': photoURL,
        'role': role.name == 'superAdmin' ? 'super_admin' : role.name,
        'createdAt': createdAt,
        if (dateOfBirth != null) 'dateOfBirth': dateOfBirth,
        if (isMinor != null) 'isMinor': isMinor,
        if (status != null)
          'status': status!.name == 'active' ? 'active' : 'suspended',
        if (suspended != null) 'suspended': suspended,
        if (notificationsEnabled != null)
          'notificationsEnabled': notificationsEnabled,
        if (acceptedTerms != null) ...{
          'acceptedTerms': acceptedTerms,
          'acceptedTermsAt': DateTime.now().millisecondsSinceEpoch,
        },
      };

  UserModel copyWith({
    String? displayName,
    String? phone,
    String? email,
    String? photoURL,
  }) {
    return UserModel(
      uid: uid,
      displayName: displayName ?? this.displayName,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      photoURL: photoURL ?? this.photoURL,
      role: role,
      createdAt: createdAt,
      dateOfBirth: dateOfBirth,
      isMinor: isMinor,
      status: status,
      suspended: suspended,
      notificationsEnabled: notificationsEnabled,
      directoryNumber: directoryNumber,
      acceptedTerms: acceptedTerms,
      blockedPeople: blockedPeople,
      hiddenContent: hiddenContent,
    );
  }

  static UserRole _parseUserRole(String? value) {
    switch (value) {
      case 'admin':
        return UserRole.admin;
      case 'super_admin':
        return UserRole.superAdmin;
      default:
        return UserRole.member;
    }
  }

  static UserStatus? _parseUserStatus(String? value) {
    switch (value) {
      case 'active':
        return UserStatus.active;
      case 'suspended':
        return UserStatus.suspended;
      default:
        return null;
    }
  }
}
