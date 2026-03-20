# Gecko 프로젝트 구조 설명

## 전체 폴더 구조

```
gecko/
├── lib/                          # Flutter 앱 소스 코드 (여기서 작업!)
│   ├── main.dart                 # 앱 시작점
│   ├── app.dart                  # 앱 설정 (테마, 라우팅)
│   │
│   ├── core/                     # 공통 유틸리티
│   │   ├── constants/            # 상수 (색상, 크기, API 주소)
│   │   ├── theme/                # 테마 (라이트/다크 모드)
│   │   ├── network/              # HTTP 통신 (Phase 3)
│   │   └── widgets/              # 공용 위젯 (버튼, 앱바 등)
│   │
│   ├── features/                 # 기능별 폴더 (화면 단위)
│   │   ├── splash/               # 스플래시 화면
│   │   ├── home/                 # 홈 (스캔 목록)
│   │   ├── capture/              # 카메라 촬영
│   │   ├── upload/               # 사진 업로드
│   │   ├── processing/           # 처리 상태
│   │   ├── viewer/               # 3D 뷰어
│   │   └── settings/             # 설정
│   │
│   ├── models/                   # 데이터 모델 (클래스 정의)
│   ├── repositories/             # 데이터 접근 계층
│   └── services/                 # 플랫폼 서비스 (카메라, 저장소)
│
├── android/                      # Android 네이티브 설정 (보통 수정 안함)
├── ios/                          # iOS 네이티브 설정
├── test/                         # 테스트 코드
├── docs/                         # 프로젝트 문서
├── pubspec.yaml                  # 패키지 의존성 설정
└── README.md                     # 프로젝트 소개
```

## 핵심 파일 설명

### `lib/core/constants/app_colors.dart`
모든 색상이 정의된 파일. UI 작업 시 여기서 색상을 가져다 쓰세요.
```dart
// 사용 예시:
Container(color: GeckoColors.primary)
Text('안녕', style: TextStyle(color: GeckoColors.textSecondary))
```

### `lib/core/theme/app_theme.dart`
앱 전체 테마 (버튼 스타일, 카드 스타일 등). 직접 수정할 일은 거의 없습니다.

### `lib/app.dart`
화면 간 이동(라우팅)이 정의된 파일. 새 화면을 추가하면 여기에도 경로를 추가해야 합니다.

### `lib/features/*/`
각 화면별 폴더. 화면(screen), 상태관리(provider), 하위 위젯(widgets/)으로 구성됩니다.

## 작업 방법

### 새 화면 추가하기
1. `lib/features/` 아래에 폴더 생성
2. `*_screen.dart` 파일 생성
3. `lib/app.dart`에 라우트 추가
4. 다른 화면에서 `context.push('/경로')` 로 이동

### 새 위젯 만들기
- 한 화면에서만 쓰는 위젯 → 해당 feature의 `widgets/` 폴더에
- 여러 화면에서 쓰는 위젯 → `lib/core/widgets/` 폴더에

### 색상 사용하기
**절대** 색상을 하드코딩하지 마세요! 반드시 `GeckoColors`에서 가져오세요.
```dart
// 좋은 예
color: GeckoColors.primary

// 나쁜 예
color: Color(0xFF00BFA5)   // 하드코딩 금지!
color: Colors.teal          // Material 색상 직접 사용 금지!
```

## 팀원별 작업 영역 (Phase 2 기준)

| 팀원 | 담당 | 주요 파일 |
|------|------|----------|
| A | 홈 화면 | `features/home/` |
| B | 촬영 화면 | `features/capture/` |
| C | 업로드/처리 화면 | `features/upload/`, `features/processing/` |
| D | 설정/공용 위젯 | `features/settings/`, `core/widgets/` |

(팀 리더가 배정해 줄 예정)
