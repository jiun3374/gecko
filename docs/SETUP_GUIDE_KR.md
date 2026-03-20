# Flutter 개발환경 설치 가이드 (Windows)

Gecko 프로젝트에 참여하기 위한 개발환경 설정 가이드입니다.

---

## 1. 사전 준비

- **OS**: Windows 10/11 64비트
- **저장 공간**: 최소 10GB 이상 여유 필요
- **RAM**: 8GB 이상 권장

---

## 2. Git 설치

1. [https://git-scm.com/download/win](https://git-scm.com/download/win) 에서 다운로드
2. 설치 시 기본 옵션으로 진행 (Next 연타)
3. 설치 확인:
   ```
   git --version
   ```

### Git 초기 설정
```bash
git config --global user.name "본인이름"
git config --global user.email "본인이메일@example.com"
```

---

## 3. Flutter SDK 설치

### 방법 A: 공식 설치 (권장)
1. [https://docs.flutter.dev/get-started/install/windows/mobile](https://docs.flutter.dev/get-started/install/windows/mobile) 접속
2. Flutter SDK zip 파일 다운로드
3. `C:\flutter` 에 압축 해제 (경로에 한글이나 공백이 없어야 함!)
4. 환경변수 PATH에 `C:\flutter\bin` 추가:
   - Windows 검색 → "환경 변수" → 시스템 환경 변수 편집
   - 사용자 변수 → Path → 편집 → 새로 만들기 → `C:\flutter\bin`
5. 터미널을 **새로 열고** 확인:
   ```
   flutter --version
   ```

### 방법 B: VS Code에서 설치
1. VS Code 설치 후 Flutter Extension 설치
2. `Ctrl+Shift+P` → "Flutter: New Project" 선택하면 SDK 설치 안내가 나옴

---

## 4. Android Studio 설치

1. [https://developer.android.com/studio](https://developer.android.com/studio) 에서 다운로드 및 설치
2. 설치 후 첫 실행 시 **Android SDK** 자동 설치됨
3. SDK Manager에서 확인:
   - `Android SDK Platform 34` (또는 최신) 설치 확인
   - `Android SDK Build-Tools` 설치 확인
   - `Android SDK Command-line Tools` 설치 확인

### Flutter/Dart 플러그인 설치
1. Android Studio → Settings (`Ctrl+Alt+S`)
2. Plugins → Marketplace
3. **Flutter** 검색 → Install (Dart도 함께 설치됨)
4. Android Studio 재시작

### Android 에뮬레이터 생성
1. Android Studio → Device Manager (우측 상단)
2. Create Device → **Pixel 7** (또는 아무 폰) 선택 → Next
3. System Image → **API 34** 다운로드 → Next → Finish
4. 생성된 에뮬레이터 ▶ 버튼으로 실행

### Android 라이선스 동의
```bash
flutter doctor --android-licenses
```
→ 모두 `y` 입력

---

## 5. VS Code 설정 (선택, 권장)

1. [https://code.visualstudio.com](https://code.visualstudio.com) 에서 설치
2. Extensions 설치:
   - **Flutter** (Dart 자동 포함)
   - **Flutter Widget Snippets** (선택)
3. VS Code에서 `Ctrl+Shift+P` → "Flutter: Select Device" → 에뮬레이터 선택

---

## 6. Flutter Doctor 실행

터미널에서 아래 명령어를 실행하고, 모든 항목에 ✓가 나오는지 확인하세요:

```bash
flutter doctor
```

정상 결과 예시:
```
[✓] Flutter (Channel stable, 3.x.x)
[✓] Android toolchain
[✓] Chrome - develop for the web
[✓] Android Studio
[✓] VS Code
[✓] Connected device
```

**에러가 나면**: 에러 메시지를 팀 채팅에 올려주세요. 함께 해결합니다.

---

## 7. 프로젝트 클론 및 실행

### 프로젝트 클론
```bash
cd ~/Desktop
git clone https://github.com/[팀계정]/gecko.git
cd gecko
```

### 의존성 설치
```bash
flutter pub get
```

### 앱 실행
```bash
# 에뮬레이터가 실행된 상태에서:
flutter run
```

또는 VS Code에서:
1. `lib/main.dart` 파일 열기
2. `F5` 키 또는 상단 "Run" → "Start Debugging"

### 실제 기기에서 실행 (USB 디버깅)
1. 안드로이드 폰 → 설정 → 개발자 옵션 → USB 디버깅 활성화
   - 개발자 옵션이 안보이면: 설정 → 휴대전화 정보 → 빌드번호 7번 탭
2. USB 케이블로 PC에 연결
3. `flutter devices` 로 기기 인식 확인
4. `flutter run` 실행

---

## 8. 자주 발생하는 문제 & 해결법

### `flutter`를 찾을 수 없습니다
→ 환경변수 PATH에 `C:\flutter\bin`이 제대로 추가되었는지 확인.
→ 터미널을 **새로** 열어야 변경사항이 적용됨.

### Android SDK 라이선스 에러
```bash
flutter doctor --android-licenses
```
→ 모두 `y` 입력

### 에뮬레이터가 안 켜짐
→ BIOS에서 **Intel VT-x** (또는 AMD-V) 가상화가 켜져 있는지 확인.
→ Windows 기능에서 **Hyper-V**, **Windows Hypervisor Platform** 활성화.

### Gradle 빌드 에러
```bash
cd android
./gradlew clean
cd ..
flutter clean
flutter pub get
flutter run
```

### `pub get` 실패
→ 네트워크 확인 (VPN 사용 시 끄고 시도)
→ `flutter clean` 후 다시 시도

---

## 9. 유용한 명령어 모음

| 명령어 | 설명 |
|--------|------|
| `flutter doctor` | 개발환경 상태 확인 |
| `flutter pub get` | 패키지 의존성 설치 |
| `flutter run` | 앱 실행 |
| `flutter clean` | 빌드 캐시 삭제 |
| `flutter devices` | 연결된 기기/에뮬레이터 목록 |
| `flutter build apk` | APK 파일 생성 |
| `r` (앱 실행 중) | Hot Reload (코드 변경 즉시 반영) |
| `R` (앱 실행 중) | Hot Restart (상태 초기화 후 재시작) |
| `q` (앱 실행 중) | 앱 종료 |

---

## 10. 추천 학습 자료

- [Flutter 공식 문서 (한국어)](https://flutter-ko.dev/)
- [Dart 언어 기초](https://dart.dev/language)
- [Flutter 위젯 카탈로그](https://docs.flutter.dev/ui/widgets)
- [YouTube: The Flutter Way](https://www.youtube.com/@TheFlutterWay) (UI 튜토리얼)
