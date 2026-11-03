/// 예산 카테고리 한 항목. 금액은 원 단위 정수.
class BudgetCategory {
  String name;
  int spent;
  int total;

  BudgetCategory({
    required this.name,
    required this.spent,
    required this.total,
  });

  int get remaining => total - spent;
  bool get over => spent > total;

  Map<String, dynamic> toJson() => {
    'name': name,
    'spent': spent,
    'total': total,
  };
  factory BudgetCategory.fromJson(Map<String, dynamic> j) => BudgetCategory(
    name: j['name'] as String,
    spent: (j['spent'] as num).toInt(),
    total: (j['total'] as num).toInt(),
  );
}
