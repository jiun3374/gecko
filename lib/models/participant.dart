/// 프로젝트 참여자/담당자.
class Participant {
  String name;
  String role; // 예: PM, 현장 소장, 설계 담당

  Participant({required this.name, required this.role});

  Map<String, dynamic> toJson() => {'name': name, 'role': role};
  factory Participant.fromJson(Map<String, dynamic> j) =>
      Participant(name: j['name'] as String, role: j['role'] as String);
}
