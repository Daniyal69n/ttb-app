enum UserRole {
  employee,
  manager,
  administrator,
  gmAdministrator,
  ceoSuperAdmin,
  storeKeeper,
}

extension UserRoleAuthority on UserRole {
  /// Shown in the app. Printed forms still use Director and GM.
  String get roleLabel => switch (this) {
    UserRole.employee => 'Employee',
    UserRole.manager => 'Manager',
    UserRole.administrator => 'Tentative Sheet Admin',
    UserRole.storeKeeper => 'Store Keeper',
    UserRole.gmAdministrator => 'GM',
    UserRole.ceoSuperAdmin => 'CEO',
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

  bool hasDuty(String duty) => authorities.contains(duty);

  bool hasAnyDuty(Iterable<String> duties) => duties.any(authorities.contains);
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
