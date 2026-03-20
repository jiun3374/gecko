# GitHub 협업 가이드

Gecko 프로젝트에서 Git/GitHub을 사용한 협업 방법을 안내합니다.

---

## 1. 기본 개념

| 용어 | 설명 |
|------|------|
| **Repository (저장소)** | 프로젝트의 모든 코드와 히스토리가 저장되는 곳 |
| **Branch (브랜치)** | 코드의 독립적인 작업 공간. 다른 사람 코드에 영향 없이 작업 가능 |
| **Commit (커밋)** | 코드 변경 사항을 저장하는 단위. "세이브 포인트" |
| **Push** | 내 컴퓨터의 커밋을 GitHub 서버로 업로드 |
| **Pull** | GitHub 서버의 최신 코드를 내 컴퓨터로 다운로드 |
| **PR (Pull Request)** | 내 브랜치의 코드를 팀 브랜치에 합쳐달라는 요청 |
| **Merge (머지)** | 브랜치를 합치는 것 |
| **Conflict (충돌)** | 같은 파일의 같은 부분을 여러 사람이 수정했을 때 발생 |

---

## 2. 브랜치 전략

우리 프로젝트는 아래와 같은 브랜치 구조를 사용합니다:

```
main           ← 항상 정상 동작하는 코드. 직접 수정 금지!
 └── dev       ← 개발 통합 브랜치. 기능이 완성되면 여기로 합침
      ├── feature/camera-capture    ← 기능 개발
      ├── feature/home-screen       ← 기능 개발
      ├── fix/upload-crash          ← 버그 수정
      └── docs/setup-guide          ← 문서 작업
```

### 브랜치 이름 규칙
- `feature/기능이름` : 새 기능 개발
- `fix/버그이름` : 버그 수정
- `docs/문서이름` : 문서 작업

---

## 3. 일일 작업 흐름

### Step 1: 최신 코드 받기 (매일 작업 시작 전!)
```bash
git checkout dev
git pull origin dev
```

### Step 2: 작업 브랜치 만들기
```bash
git checkout -b feature/내기능이름
```
예시: `git checkout -b feature/home-screen`

### Step 3: 코드 작업하기
VS Code나 Android Studio에서 코드를 수정합니다.

### Step 4: 변경 사항 확인
```bash
git status
```
→ 수정된 파일 목록이 보입니다 (빨간색: 아직 스테이징 안됨)

### Step 5: 변경 파일 스테이징 (추가)
```bash
# 특정 파일만 추가
git add lib/features/home/home_screen.dart

# 여러 파일 한번에 추가
git add lib/features/home/

# 모든 변경 파일 추가 (주의해서 사용)
git add .
```

### Step 6: 커밋하기
```bash
git commit -m "feat: 홈 화면 스캔 목록 UI 구현"
```

### Step 7: GitHub에 Push
```bash
git push origin feature/내기능이름
```

### Step 8: PR (Pull Request) 만들기
1. GitHub 웹사이트에서 저장소 페이지로 이동
2. "Compare & pull request" 버튼 클릭 (push 직후 나타남)
3. PR 정보 작성:
   - **제목**: 간결하게 (예: "feat: 홈 화면 스캔 목록 구현")
   - **설명**: 무엇을 했는지, 스크린샷 첨부
   - **Base branch**: `dev` (중요! main이 아닌 dev로!)
4. "Create pull request" 클릭
5. 팀 리더에게 리뷰 요청

---

## 4. 커밋 메시지 규칙

커밋 메시지는 아래 형식을 따라주세요:

```
타입: 설명
```

### 타입 종류
| 타입 | 언제 사용? | 예시 |
|------|-----------|------|
| `feat` | 새 기능 추가 | `feat: 카메라 촬영 화면 구현` |
| `fix` | 버그 수정 | `fix: 사진 저장 시 크래시 수정` |
| `docs` | 문서 수정 | `docs: README 업데이트` |
| `style` | UI/디자인 변경 (코드 로직 변경 없음) | `style: 홈 화면 카드 간격 조정` |
| `refactor` | 코드 구조 개선 (기능 변경 없음) | `refactor: 스캔 모델 클래스 분리` |

### 좋은 커밋 메시지 예시
```
feat: 스캔 카드 위젯 구현
fix: 업로드 진행률 표시 안되는 문제 수정
style: 설정 화면 패딩 조정
docs: 촬영 가이드 내용 추가
```

### 나쁜 커밋 메시지 예시
```
수정함              ← 뭘 수정했는지 모름
ㅋㅋ                ← ???
asdf               ← ???
작업 중             ← 무슨 작업?
```

---

## 5. 코드 리뷰 방법

### 리뷰 요청 받았을 때
1. GitHub에서 PR 페이지 열기
2. "Files changed" 탭에서 변경된 코드 확인
3. 궁금한 점이나 개선 사항이 있으면 해당 줄에 댓글 남기기
4. 리뷰 완료 후:
   - 문제 없으면: "Approve" 선택 후 "Submit review"
   - 수정 필요하면: "Request changes" 선택 후 "Submit review"

### 리뷰 피드백 받았을 때
1. 피드백 내용 확인
2. 코드 수정
3. 수정 후 커밋 & 푸시 (PR이 자동으로 업데이트됨)
4. 리뷰어에게 수정했다고 알리기

---

## 6. 충돌(Conflict) 해결

같은 파일을 여러 사람이 동시에 수정하면 충돌이 발생할 수 있습니다.

### 충돌 발생 시 해결 방법
```bash
# 1. dev 브랜치의 최신 코드를 내 브랜치에 합치기
git checkout 내브랜치
git pull origin dev
```

충돌이 있으면 파일에 이런 표시가 나타남:
```
<<<<<<< HEAD
내가 작성한 코드
=======
다른 사람이 작성한 코드
>>>>>>> dev
```

### 해결 방법
1. VS Code에서 충돌 파일 열기
2. 위의 `<<<<<<<`, `=======`, `>>>>>>>` 마커를 보고:
   - 내 코드를 유지하려면: "Accept Current Change"
   - 상대 코드를 유지하려면: "Accept Incoming Change"
   - 둘 다 필요하면: "Accept Both Changes" 후 수동 정리
3. 마커가 모두 제거된 후:
   ```bash
   git add .
   git commit -m "fix: merge conflict 해결"
   git push origin 내브랜치
   ```

### 충돌 예방 팁
- **매일 작업 전** `git pull origin dev` 하기
- 같은 파일을 동시에 수정하지 않도록 팀원과 소통하기
- 작업 단위를 작게 유지하고, 자주 PR 만들기

---

## 7. 자주 쓰는 Git 명령어

| 명령어 | 설명 |
|--------|------|
| `git status` | 현재 변경 상태 확인 |
| `git branch` | 브랜치 목록 보기 |
| `git checkout 브랜치명` | 다른 브랜치로 이동 |
| `git checkout -b 브랜치명` | 새 브랜치 만들고 이동 |
| `git add 파일명` | 파일을 커밋 대상에 추가 |
| `git commit -m "메시지"` | 커밋 만들기 |
| `git push origin 브랜치명` | GitHub에 업로드 |
| `git pull origin 브랜치명` | GitHub에서 최신 코드 받기 |
| `git log --oneline` | 커밋 히스토리 보기 (간단히) |
| `git diff` | 변경된 내용 보기 |
| `git stash` | 현재 작업 임시 저장 (브랜치 이동 시 유용) |
| `git stash pop` | 임시 저장한 작업 복원 |

---

## 8. GitHub Desktop (GUI 도구) - 선택사항

터미널이 어려우면 GitHub Desktop 사용을 추천합니다:

1. [https://desktop.github.com](https://desktop.github.com) 에서 설치
2. GitHub 계정으로 로그인
3. "Clone a Repository" → 프로젝트 저장소 선택
4. GUI로 브랜치 생성, 커밋, 푸시, PR 모두 가능

---

## 9. 트러블슈팅

### "fatal: not a git repository"
→ 프로젝트 폴더 안에서 명령어를 실행하고 있는지 확인
```bash
cd ~/Desktop/gecko
```

### Push 시 권한 에러
→ GitHub에 SSH 키 또는 Personal Access Token 설정 필요
→ [GitHub 토큰 생성 가이드](https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/creating-a-personal-access-token)

### "Your branch is behind"
```bash
git pull origin dev
```
→ 최신 코드를 먼저 받은 후 다시 push

### 실수로 main에 커밋했을 때
```bash
# 커밋을 취소하지 않고 새 브랜치로 옮기기
git branch 새브랜치이름
git checkout dev
```
→ 팀 리더에게 도움 요청!

---

## 10. PR 템플릿

PR을 만들 때 아래 형식으로 작성해주세요:

```markdown
## 변경 사항
- 어떤 기능을 만들었는지 / 어떤 버그를 고쳤는지 설명

## 스크린샷 (UI 변경 시)
| Before | After |
|--------|-------|
| 스크린샷 | 스크린샷 |

## 체크리스트
- [ ] 에뮬레이터에서 실행 확인
- [ ] 기존 기능이 깨지지 않음
- [ ] 커밋 메시지 규칙 준수
```
