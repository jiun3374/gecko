import 'package:flutter/foundation.dart';

import '../../models/annotation.dart';
import '../../models/annotation_status.dart';
import '../../services/local_storage_service.dart';

/// 주석 상태 관리(로컬). 고객 작성 / 시공사 답변·상태변경.
class AnnotationProvider extends ChangeNotifier {
  final LocalStorageService _storage;
  List<Annotation> _items = [];

  AnnotationProvider({LocalStorageService? storage})
    : _storage = storage ?? LocalStorageService();

  Future<void> loadAll() async {
    _items = await _storage.loadAnnotations();
    notifyListeners();
  }

  List<Annotation> forProject(String projectId) =>
      _items.where((a) => a.projectId == projectId).toList()
        ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> add(Annotation a) async {
    _items.add(a);
    await _persist();
  }

  Future<void> reply(
    String id,
    String text, {
    AnnotationStatus status = AnnotationStatus.resolved,
  }) async {
    _replace(
      id,
      (a) => a.copyWith(reply: text, status: status, replyAt: DateTime.now()),
    );
    await _persist();
  }

  Future<void> setStatus(String id, AnnotationStatus status) async {
    _replace(id, (a) => a.copyWith(status: status));
    await _persist();
  }

  Future<void> remove(String id) async {
    _items.removeWhere((a) => a.id == id);
    await _persist();
  }

  void _replace(String id, Annotation Function(Annotation) f) {
    final i = _items.indexWhere((a) => a.id == id);
    if (i != -1) _items[i] = f(_items[i]);
  }

  Future<void> _persist() async {
    await _storage.saveAnnotations(_items);
    notifyListeners();
  }
}
