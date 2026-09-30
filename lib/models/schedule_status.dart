enum ScheduleStatus { completed, inProgress, planned }

extension ScheduleStatusLabel on ScheduleStatus {
  String get label => switch (this) {
        ScheduleStatus.completed => '완료',
        ScheduleStatus.inProgress => '진행중',
        ScheduleStatus.planned => '예정',
      };
}

ScheduleStatus scheduleStatusFromName(String? name) =>
    ScheduleStatus.values.firstWhere((s) => s.name == name,
        orElse: () => ScheduleStatus.planned);
