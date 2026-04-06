# 서버 터널링 설정 가이드 (ngrok)

서버 PC와 테스트 핸드폰이 다른 네트워크에 있을 때,  
ngrok을 사용해 서버를 외부에서 접속 가능하게 만드는 방법입니다.

---

## 서버팀 작업 (이호경, 송승호)

### 1. ngrok 설치

1. https://ngrok.com 가입 (무료)
2. 운영체제에 맞게 다운로드 후 설치

### 2. 인증 토큰 등록 (최초 1회)

ngrok 대시보드에서 토큰을 복사한 뒤 터미널에서 실행:

```bash
ngrok config add-authtoken <사이트에서_복사한_토큰>
```

### 3. 서버 실행 후 터널 열기

FastAPI 서버를 먼저 실행한 뒤:

```bash
ngrok http 8000
```

> 포트번호가 8000이 아니면 실제 사용 중인 포트로 변경하세요.

### 4. 생성된 URL 공유

실행하면 아래와 같은 출력이 나옵니다:

```
Forwarding  https://xxxx-xxx.ngrok-free.app -> http://localhost:8000
```

`https://xxxx-xxx.ngrok-free.app` 이 주소를 Flutter 팀에게 공유하세요.

---

## Flutter 팀 작업 (천지운, 이정민)

### 앱에서 서버 주소 설정

1. 앱 실행 → 홈 화면 우측 상단 **설정(톱니바퀴)** 아이콘 탭
2. **서버 주소** 항목 탭
3. 서버팀에게 받은 URL 입력 (예: `https://xxxx-xxx.ngrok-free.app`)
4. **저장** 탭

이후 촬영 → 업로드하면 해당 서버로 전송됩니다.

---

## 주의사항

- ngrok 무료 버전은 **재시작할 때마다 URL이 바뀝니다.**  
  → 서버를 다시 켰으면 새 URL을 받아서 앱 설정에 다시 입력해야 합니다.
- 같은 Wi-Fi에서 작업할 경우 ngrok 없이 서버 PC의 사설 IP로 직접 연결 가능합니다.  
  (예: `http://192.168.0.100:8000`)

---

## API 엔드포인트 확인

Flutter 앱이 기대하는 서버 API 형식입니다.  
서버팀은 아래 형식과 맞는지 확인해주세요:

| 엔드포인트 | 메서드 | 요청 형식 | 응답 형식 |
|-----------|--------|----------|----------|
| `/v1/scans` | POST | `{ "name": "...", "photo_count": 20, "has_video": true }` | `{ "scan_id": "abc123" }` |
| `/v1/scans/{id}/photos` | POST | multipart form, field: `files` (복수) | 200 OK |
| `/v1/scans/{id}/video` | POST | multipart form, field: `file` (단수) | 200 OK |
| `/v1/scans/{id}/process` | POST | 없음 | 200 OK |
| `/v1/scans/{id}/status` | GET | 없음 | `{ "progress": 0.5, "stage": "...", "is_completed": false, "is_failed": false }` |
| `/v1/scans/{id}/model` | GET | 없음 | PLY 파일 (바이너리) |

> 형식이 다를 경우 Flutter 쪽 `lib/services/api_service.dart`를 수정해야 합니다.
