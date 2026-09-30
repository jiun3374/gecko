// lib/core/utils/file_name.dart

/// 경로에서 파일명만 꺼낸다. '/'와 '\' 모두 지원.
String fileNameOf(String path) => path.split(RegExp(r'[\\/]')).last;
