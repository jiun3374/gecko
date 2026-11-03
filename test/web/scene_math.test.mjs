// 실행: node --test test/web/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  fitSimilarity,
  applySimilarity,
  pairCamerasWithPoses,
  roomToScene,
  collideWalls,
  estimateUp,
  quatFromTo,
  rotateVec,
  percentile,
  buildSceneFrame,
  yawPitchFromForward,
  camerasMatchScene,
  walkStep,
  estimateCameraOffset,
} from '../../assets/web/lib/scene_math.js';

const close = (a, b, eps = 1e-6) =>
  assert.ok(Math.abs(a - b) < eps, `${a} ≈ ${b}`);
const closeVec = (a, b, eps = 1e-6) => a.forEach((v, i) => close(v, b[i], eps));

/** Y축(월드 아래 방향) 기준 yaw 회전한 OpenCV c2w 카메라. 사진이 똑바른(가로 위=−y) 경우. */
function uprightCam(yawDeg, position, worldDown = [0, 1, 0]) {
  const a = (yawDeg * Math.PI) / 180;
  // 카메라 축(월드 좌표): x=오른쪽, y=아래, z=전방
  const z = [Math.sin(a), 0, Math.cos(a)];
  const y = worldDown;
  const x = [y[1] * z[2] - y[2] * z[1], y[2] * z[0] - y[0] * z[2], y[0] * z[1] - y[1] * z[0]];
  return {
    position,
    rotation: [
      [x[0], y[0], z[0]],
      [x[1], y[1], z[1]],
      [x[2], y[2], z[2]],
    ],
  };
}

/** 폰을 세로로 들고 센서 방향(가로) 그대로 저장한 사진: 사진의 왼쪽(−x)이 실제 위. */
function sidewaysCam(yawDeg, position) {
  const c = uprightCam(yawDeg, position);
  const R = c.rotation;
  // 새 x = 기존 y(아래)… 즉 −x가 위가 되도록: x' = down, y' = −right
  const col = (j) => [R[0][j], R[1][j], R[2][j]];
  const right = col(0), down = col(1), fwd = col(2);
  const x2 = down;
  const y2 = right.map((v) => -v);
  return {
    position,
    rotation: [
      [x2[0], y2[0], fwd[0]],
      [x2[1], y2[1], fwd[1]],
      [x2[2], y2[2], fwd[2]],
    ],
  };
}

test('quatFromTo / rotateVec: a를 b로 돌린다 (반대 방향 포함)', () => {
  closeVec(rotateVec(quatFromTo([1, 0, 0], [0, 1, 0]), [1, 0, 0]), [0, 1, 0]);
  closeVec(rotateVec(quatFromTo([0, -1, 0], [0, 1, 0]), [0, -1, 0]), [0, 1, 0]);
  closeVec(rotateVec(quatFromTo([0, 1, 0], [0, 1, 0]), [0, 0, 1]), [0, 0, 1]);
});

test('estimateUp: 똑바른 사진이면 −y 평균 (COLMAP은 월드 +y가 아래)', () => {
  const cams = [0, 90, 180, 270].map((d) => uprightCam(d, [0, 0, 0]));
  closeVec(estimateUp(cams), [0, -1, 0]);
});

test('estimateUp: 옆으로 누운(센서 방향) 사진이면 −x 평균', () => {
  const cams = [0, 90, 180, 270].map((d) => sidewaysCam(d, [0, 0, 0]));
  closeVec(estimateUp(cams), [0, -1, 0]);
});

test('estimateUp: 카메라 방향이 제각각이면 null', () => {
  const cams = [
    uprightCam(0, [0, 0, 0], [0, 1, 0]),
    uprightCam(0, [0, 0, 0], [0, -1, 0]),
  ];
  assert.equal(estimateUp(cams), null);
});

test('percentile', () => {
  const xs = Array.from({ length: 101 }, (_, i) => i);
  assert.equal(percentile(xs, 0.05), 5);
  assert.equal(percentile(xs, 0.95), 95);
  assert.equal(percentile([], 0.5), null);
});

test('buildSceneFrame: 위아래가 뒤집힌 장면을 Y-up으로 정렬하고 눈높이·중심·간격을 계산', () => {
  // COLMAP 월드: +y가 아래. 사람은 y=-1.5(바닥 위 1.5)에서 반지름 2m 원을 돌며 안쪽을 봄
  const cams = [];
  for (let i = 0; i < 12; i++) {
    const a = (i / 12) * 2 * Math.PI;
    const pos = [2 * Math.sin(a), -1.5, 2 * Math.cos(a)];
    const yawDeg = (a * 180) / Math.PI + 180; // 중심을 바라봄
    cams.push(uprightCam(yawDeg, pos));
  }
  const f = buildSceneFrame(cams);
  assert.equal(f.aligned, true);
  // 정렬 후 눈높이는 +1.5
  close(f.eyeY, 1.5, 1e-6);
  closeVec(f.center, [0, 1.5, 0], 1e-6);
  close(f.radius, 2, 1e-6);
  // 인접 카메라 간격 = 2·2·sin(15°)
  close(f.step, 4 * Math.sin(Math.PI / 12), 1e-6);
  // 첫 카메라는 −z 방향(원점 쪽)을 수평으로 바라봄
  closeVec(f.cams[0].position, [0, 1.5, 2], 1e-6);
  closeVec(f.cams[0].forward, [0, 0, -1], 1e-6);
});

test('buildSceneFrame: 축 반전(flip)을 먼저 적용한 좌표로 계산', () => {
  const cams = [0, 90, 180, 270].map((d) => uprightCam(d, [1, -1.5, 0]));
  const f = buildSceneFrame(cams, [-1, 1, 1]);
  assert.equal(f.aligned, true);
  close(f.eyeY, 1.5, 1e-6);
});

test('buildSceneFrame: 카메라가 없으면 정렬하지 않음', () => {
  const f = buildSceneFrame([]);
  assert.equal(f.aligned, false);
  assert.deepEqual(f.quaternion, [0, 0, 0, 1]);
});

test('yawPitchFromForward: three.js 카메라(−z 전방) 기준', () => {
  const a = yawPitchFromForward([0, 0, -1]);
  close(a.yaw, 0);
  close(a.pitch, 0);
  const b = yawPitchFromForward([-1, 0, 0]);
  close(b.yaw, Math.PI / 2);
  const c = yawPitchFromForward([0, 1, 0]);
  close(c.pitch, Math.PI / 2);
});

/** 원점 주위 반지름 0.5 구에 흩어진 점 */
function blob(n = 400) {
  const pts = [];
  for (let i = 0; i < n; i++) {
    const a = i * 2.399963;
    const z = 1 - (2 * (i + 0.5)) / n;
    const r = Math.sqrt(1 - z * z) * 0.5;
    pts.push([Math.cos(a) * r, z * 0.5, Math.sin(a) * r]);
  }
  return pts;
}

function ringLookingAtOrigin(offset = [0, 0, 0]) {
  const cams = [];
  for (let i = 0; i < 12; i++) {
    const a = (i / 12) * 2 * Math.PI;
    const pos = [3 * Math.sin(a) + offset[0], offset[1], 3 * Math.cos(a) + offset[2]];
    cams.push(uprightCam((a * 180) / Math.PI + 180, pos));
  }
  return cams;
}

test('camerasMatchScene: 카메라가 모델을 바라보면 ok', () => {
  const r = camerasMatchScene(ringLookingAtOrigin(), blob());
  assert.equal(r.ok, true);
  assert.ok(r.front > r.back * 2);
});

test('camerasMatchScene: 모델만 옮겨진(좌표계 불일치) 경우 ok=false', () => {
  const r = camerasMatchScene(ringLookingAtOrigin([20, 0, 0]), blob());
  assert.equal(r.ok, false);
});

test('camerasMatchScene: 카메라나 점이 없으면 ok=false', () => {
  assert.equal(camerasMatchScene([], blob()).ok, false);
  assert.equal(camerasMatchScene(ringLookingAtOrigin(), []).ok, false);
});

test('walkStep: 조이스틱 위(−y)는 바라보는 방향으로, 오른쪽(+x)은 오른쪽으로 이동', () => {
  // yaw 0 = −z를 봄, 오른쪽 = +x
  closeVec(walkStep([0, 1.5, 0], 0, [0, -1], 2, 0.5), [0, 1.5, -1]);
  closeVec(walkStep([0, 1.5, 0], 0, [1, 0], 2, 0.5), [1, 1.5, 0]);
  // yaw 90° = −x를 봄 (yawPitchFromForward와 같은 규약)
  const yaw = yawPitchFromForward([-1, 0, 0]).yaw;
  closeVec(walkStep([0, 1.5, 0], yaw, [0, -1], 1, 1), [-1, 1.5, 0]);
  // 높이는 바뀌지 않는다
  close(walkStep([0, 2, 0], 0.7, [0.5, -0.5], 3, 0.2)[1], 2);
});

test('estimateCameraOffset: 모델만 옮겨진(centered) 경우 이동량을 되찾는다', () => {
  // 카메라는 원래 좌표, 모델만 원점 근처로 옮겨짐 → 그대로면 카메라 시야에 모델이 없다
  const cams = ringLookingAtOrigin([12, 0.8, -9]);
  // 한쪽에 몰린 조각 뭉치 때문에 '모델 평균'이 실제 모델 중심과 어긋난 상황
  const pts = [...blob(), ...Array.from({ length: 60 }, (_, i) => [-4 + (i % 5) * 0.1, 0, 3])];
  assert.equal(camerasMatchScene(cams, pts).ok, false);
  const r = estimateCameraOffset(cams, pts);
  assert.equal(r.ok, true);
  closeVec(r.offset, [12, 0.8, -9], 0.35);
});

test('estimateCameraOffset: 이미 맞으면 이동량 0', () => {
  const r = estimateCameraOffset(ringLookingAtOrigin(), blob());
  assert.equal(r.ok, true);
  closeVec(r.offset, [0, 0, 0], 1e-9);
});

test('buildSceneFrame: offset을 빼서 카메라 위치를 모델 좌표에 맞춘다', () => {
  const cams = [0, 90, 180, 270].map((d) => uprightCam(d, [1, -1.5, 0]));
  const f = buildSceneFrame(cams, [1, 1, 1], [0, 0.5, 0]);
  // 정렬(위아래 180°) 후 y=1.5, offset(정렬 좌표) 0.5를 빼면 1.0
  close(f.eyeY, 1.0, 1e-6);
});

test('buildSceneFrame: cameras.json 의 img_name 을 유지한다 (views.json start/path 매칭용)', () => {
  const cams = [
    { ...uprightCam(0, [0, -1.5, 0]), img_name: 'photo_001' },
    { ...uprightCam(90, [1, -1.5, 0]), img_name: 'photo_002' },
    { position: [9, 9, 9] }, // rotation 없음 → 빠짐
  ];
  const f = buildSceneFrame(cams);
  assert.deepEqual(f.cams.map((c) => c.name), ['photo_001', 'photo_002']);
});

test('buildSceneFrame: up을 주면 추정이 안 되는 장면도 그 축을 +y로 세운다 (COLMAP [0,-1,0])', () => {
  // 카메라 방향이 제각각이라 추정은 null → 정렬 실패. 서버 규칙(−y가 위)을 주면 정렬된다.
  const cams = [
    uprightCam(0, [0, -1.5, 0], [0, 1, 0]),
    uprightCam(0, [1, -1.5, 0], [0, -1, 0]),
  ];
  assert.equal(buildSceneFrame(cams).aligned, false);
  const fixed = buildSceneFrame(cams, [1, 1, 1], [0, 0, 0], [0, -1, 0]);
  assert.equal(fixed.aligned, true);
  close(fixed.eyeY, 1.5, 1e-6);
});

test('fitSimilarity: 크기·회전·이동을 되찾는다', () => {
  const q = quatFromTo([1, 0, 0], [0, 0, 1]);
  const T0 = { s: 2.5, q, t: [1, -2, 3] };
  const src = [[0, 0, 0], [1, 0, 0], [0, 1, 0], [0, 0, 1], [1, 1, 0.5], [2, -1, 1]];
  const dst = src.map((p) => applySimilarity(T0, p));
  const T = fitSimilarity(src, dst);
  close(T.s, 2.5, 1e-6);
  assert.ok(T.rms < 1e-6);
  closeVec(applySimilarity(T, [3, 2, 1]), applySimilarity(T0, [3, 2, 1]), 1e-6);
});

test('pairCamerasWithPoses: 서버 숫자 이름 n → 업로드 순번 n-1, 다른 세그먼트는 뺀다', () => {
  const cams = [{ name: '00001', position: [0, 0, 0] }, { name: '00003', position: [1, 0, 0] }, { name: 'x', position: [9, 9, 9] }];
  const frames = [
    { upload_index: 0, file_name: 'photo_001.jpg', position: [10, 0, 0], segment: 0 },
    { upload_index: 1, file_name: 'photo_002.jpg', position: [11, 0, 0], segment: 0 },
    { upload_index: 2, file_name: 'photo_003.jpg', position: [12, 0, 0], segment: 1 },
  ];
  assert.deepEqual(pairCamerasWithPoses(cams, frames, 0), { src: [[10, 0, 0]], dst: [[0, 0, 0]] });
  assert.equal(pairCamerasWithPoses(cams, frames, null).src.length, 2);
});

test('roomToScene: ARCore 바닥·벽을 모델 좌표로 옮긴다', () => {
  const T0 = { s: 0.5, q: [0, 0, 0, 1], t: [0, 3, 0] };
  const frames = [];
  const cams = [];
  for (let i = 0; i < 8; i++) {
    const p = [Math.cos(i), 1.4 + 0.1 * Math.sin(3 * i), Math.sin(i) * 2];
    frames.push({ upload_index: i, position: p, segment: 0 });
    cams.push({ name: String(i + 1).padStart(5, '0'), position: applySimilarity(T0, p) });
  }
  const room = { segment: 0, floor_y: 0, walls: [[-2, -3, 2, -3]] };
  const r = roomToScene(room, cams, frames);
  close(r.floorY, 3, 1e-6);
  close(r.scale, 0.5, 1e-6);
  closeVec(r.walls[0], [-1, -1.5, 1, -1.5], 1e-6);
  assert.equal(r.floorPlanWalls[0].source, 'legacy');
  assert.equal(r.floorPlanWalls[0].inferred, true, '출처 없는 옛 벽은 확정하지 않는다');
  assert.equal(roomToScene(room, cams.slice(0, 3), frames), null, '짝이 적으면 끔');
});

test('roomToScene: 관측/수동/윤곽 출처와 원본 인덱스를 보존하고 잘못된 벽 제외', () => {
  const positions = [[0, 1, 0], [1, 1, 0], [1, 1, 1], [0, 1, 1], [2, 1.2, 0], [2, 1, 1]];
  const frames = positions.map((position, i) => ({ upload_index: i, position, segment: 0 }));
  const cams = positions.map((position, i) => ({ name: String(i + 1), position }));
  const result = roomToScene({
    floor_y: 0, segment: 0,
    walls: [[0, 0, 2, 0], [NaN, 0, 2, 0], [0, 2, 2, 2], [0, 0, 0, 2], [0, 0, 0, 0]],
    wall_sources: ['manual', 'ar', 'outline', 'ar', 'manual'],
  }, cams, frames);
  assert.ok(result);
  assert.equal(result.walls.length, 3);
  assert.deepEqual(result.floorPlanWalls.map((w) => w.source), ['manual', 'outline', 'ar']);
  assert.deepEqual(result.floorPlanWalls.map((w) => w.inferred), [false, true, false]);
  assert.deepEqual(result.floorPlanWalls.map((w) => w.observed), [true, false, true]);
  assert.ok(result.floorPlanWalls[0].confidence > result.floorPlanWalls[1].confidence);
});

test('collideWalls: 벽을 뚫지 못하고 따라 미끄러진다', () => {
  const walls = [[-5, 0, 5, 0]]; // z = 0 벽
  const p = collideWalls([1, 1.5, 0.05], walls, 0.3);
  close(p[2], 0.3, 1e-9);
  close(p[0], 1, 1e-9);
  assert.deepEqual(collideWalls([1, 1.5, 2], walls, 0.3), [1, 1.5, 2]);
});
