# 서버 API 연동 마이그레이션 (gs_docker 호환)

> 작성일: 2026-04-13

## 배경

서버팀이 Cloudflare 터널(`trycloudflare.com`)로 gs_docker 서버를 배포한 뒤, Flutter 앱에서 404 오류가 발생했다.
원인은 앱이 기대하는 API 구조와 실제 서버 API 구조가 완전히 달랐기 때문이다.

## 변경 전후 비교

### API 엔드포인트

| 항목 | 변경 전 (앱) | 변경 후 (gs_docker) |
|---|---|---|
| URL prefix | `/v1` 자동 추가 | prefix 없음 |
| 세션 생성 | `POST /v1/scans` | 없음 |
| 사진 업로드 | `POST /v1/scans/{id}/photos` | 없음 |
| 영상 업로드 | `POST /v1/scans/{id}/video` | 없음 |
| 처리 시작 | `POST /v1/scans/{id}/process` | 없음 |
| 작업 생성+업로드+처리 | 없음 | `POST /jobs` |
| 상태 조회 | `GET /v1/scans/{id}/status` | `GET /jobs/{job_id}` |
| 모델 다운로드 | `GET /v1/scans/{id}/model` | 미구현 (서버팀 작업 필요) |
| 로그 조회 | 없음 | `GET /jobs/{job_id}/log` |

### 업로드 방식

| 항목 | 변경 전 | 변경 후 |
|---|---|---|
| 흐름 | 세션 생성 → 사진 업로드 → 영상 업로드 → 처리 시작 (4단계) | `POST /jobs`로 영상 업로드+처리 시작 (1단계) |
| 파일 | 사진/영상 각각 업로드 | 영상 파일 1개만 업로드 |
| 폼 필드 | `files` (사진), `file` (영상) | `file` (영상), `trainer`, `fps`, `iterations` |

## 수정된 파일

### 1. `lib/core/constants/api_constants.dart`
- `devBaseUrl`에서 `/v1` 제거
- `/scans` 기반 엔드포인트 → `/jobs` 기반으로 교체

### 2. `lib/features/settings/settings_screen.dart`
- `_normalizeUrl()`에서 `/v1` 자동 추가 → 자동 제거로 변경
- 기본 프로토콜 `http://` → `https://` (Cloudflare 터널 호환)
- 힌트 텍스트 업데이트

### 3. `lib/main.dart`
- `_migrateUrl()` 추가: 앱 시작 시 저장된 URL에서 `/v1` 자동 제거
- SharedPreferences에도 정규화된 URL 재저장

### 4. `lib/services/api_service.dart`
- `createScan()`, `uploadPhotos()`, `uploadVideo()`, `startProcessing()` 4개 메서드 삭제
- `createJob()` 1개 메서드로 통합 (`POST /jobs`)
- `getProcessingStatus()` 엔드포인트 변경
- `downloadModel()` 시그니처 변경 (serverId → modelUrl)

### 5. `lib/repositories/scan_repository.dart`
- `createAndUploadScan()`: 4단계 → `createJob()` 단일 호출
- 영상 파일 필수 검증 추가
- `downloadModel()`: modelUrl 기반으로 변경

### 6. `lib/models/processing_status.dart`
- `fromJson()` 방어적 파싱: `job_id`/`scan_id`/`id` fallback
- `isProcessing`/`isCompleted`/`isFailed`에 다양한 상태값 호환
- `_parseProgress()` 헬퍼 추가 (num/String 모두 처리)

### 7. `lib/features/processing/processing_provider.dart`
- COLMAP 단계 → gsplat 단계로 변경 (전처리/학습/모델추출)
- `_downloadModel()`에 modelUrl 전달
- modelUrl이 null인 경우 방어 처리

### 8. `android/settings.gradle.kts`
- Kotlin 1.8.22 → 2.1.0 업그레이드 (Flutter 지원 중단 대비)

## APK 빌드 시 주의사항

release 빌드에서 Flutter의 아이콘 tree-shaking이 Material Icons 폰트를 과도하게 축소하여 아이콘이 깨질 수 있다.
빌드 시 반드시 아래 플래그를 사용할 것:

```bash
flutter build apk --no-tree-shake-icons
```

## 서버팀 추가 요청사항 (미해결)

앱의 처리 상태 폴링과 모델 다운로드가 동작하려면 서버에서 아래 응답이 필요하다.

### `GET /jobs/{job_id}` 응답 형식

```json
{
  "job_id": "abc123",
  "status": "completed",
  "progress": 1.0,
  "model_url": "/jobs/abc123/model"
}
```

- `status`: `"queued"` / `"processing"` / `"completed"` / `"failed"` 중 하나
- `progress`: 0.0 ~ 1.0
- `model_url`: 완료 시 PLY 다운로드 경로

### 모델 다운로드 엔드포인트

```
GET /jobs/{job_id}/model → PLY 파일 바이너리 반환
```

## 현재 상태

- [x] 서버 URL 연결 (404 해결)
- [x] 영상 업로드 (`POST /jobs`)
- [ ] 처리 상태 폴링 (서버 응답 형식 맞추기 필요)
- [ ] PLY 모델 다운로드 (서버 엔드포인트 필요)
- [ ] Unity 뷰어에서 PLY 렌더링 (김은서 재export 대기)
