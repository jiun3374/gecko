import 'schedule_status.dart';

/// 시공 단계별 일정 한 항목.
class ScheduleItem {
  final String id;
  String name;
  DateTime? startDate;
  DateTime? endDate;
  ScheduleStatus status;

  ScheduleItem({
    required this.id,
    required this.name,
    this.startDate,
    this.endDate,
    this.status = ScheduleStatus.planned,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'startDate': startDate?.toIso8601String(),
        'endDate': endDate?.toIso8601String(),
        'status': status.name,
      };

  factory ScheduleItem.fromJson(Map<String, dynamic> j) => ScheduleItem(
        id: j['id'] as String,
        name: j['name'] as String,
        startDate: j['startDate'] == null
            ? null
            : DateTime.parse(j['startDate'] as String),
        endDate: j['endDate'] == null
            ? null
            : DateTime.parse(j['endDate'] as String),
        status: scheduleStatusFromName(j['status'] as String?),
      );
}
