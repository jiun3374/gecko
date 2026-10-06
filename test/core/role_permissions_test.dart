import 'package:flutter_test/flutter_test.dart';
import 'package:gecko/core/auth/role_permissions.dart';
import 'package:gecko/models/user_role.dart';

void main() {
  test('contractor can manage everything', () {
    const r = UserRole.contractor;
    expect(r.canCreateProject, true);
    expect(r.canUploadScan, true);
    expect(r.canRunScan, true);
    expect(r.canAnswerAnnotation, true);
    expect(r.canEditBudgetSchedule, true);
    expect(r.canSeeCompanyDashboard, true);
    expect(r.canAddAnnotation, false);
  });
  test('client is view + ask only', () {
    const r = UserRole.client;
    expect(r.canCreateProject, false);
    expect(r.canUploadScan, false);
    expect(r.canRunScan, false);
    expect(r.canAnswerAnnotation, false);
    expect(r.canEditBudgetSchedule, false);
    expect(r.canSeeCompanyDashboard, false);
    expect(r.canAddAnnotation, true);
  });
}
