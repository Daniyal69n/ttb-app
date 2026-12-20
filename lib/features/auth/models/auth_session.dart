enum UserRole {
  employee,
  manager,
  administrator,
  gmAdministrator,
  ceoSuperAdmin,
  storeKeeper,
}

extension UserRoleAuthority on UserRole {
  /// Shown in the app. Job titles such as GM and Director stay on printed forms.
  String get levelLabel => switch (this) {
    UserRole.employee || UserRole.manager => 'Level 1',
    UserRole.administrator || UserRole.storeKeeper => 'Level 2',
    UserRole.gmAdministrator => 'Level 3',
    UserRole.ceoSuperAdmin => 'Level 4',
  };
}

class AuthUser {
  const AuthUser({
    required this.id,
    required this.email,
    required this.role,
    this.employeeId,
    this.displayName,
    this.profile = const EmployeeProfile(),
    this.authorities = const {},
  });

  final String id;
  final String email;
  final UserRole role;
  final String? employeeId;
  final String? displayName;
  final EmployeeProfile profile;
  final Set<String> authorities;
}

class EmployeeProfile {
  const EmployeeProfile({
    this.phoneNumber,
    this.department,
    this.jobTitle,
    this.supervisorName,
    this.dateOfBirth,
    this.address,
    this.emergencyContactName,
    this.emergencyContactPhone,
    this.photoUrl,
  });

  final String? phoneNumber;
  final String? department;
  final String? jobTitle;
  final String? supervisorName;
  final DateTime? dateOfBirth;
  final String? address;
  final String? emergencyContactName;
  final String? emergencyContactPhone;
  final String? photoUrl;
}

class AuthSession {
  const AuthSession({required this.user, this.expiresAt});

  final AuthUser user;
  final DateTime? expiresAt;
}
