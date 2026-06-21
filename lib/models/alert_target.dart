enum AlertTarget { client, all }

extension AlertTargetLabel on AlertTarget {
  String get label => switch (this) {
        AlertTarget.client => '고객',
        AlertTarget.all => '전체',
      };
}

AlertTarget alertTargetFromName(String? name) =>
    AlertTarget.values.firstWhere((t) => t.name == name,
        orElse: () => AlertTarget.all);
