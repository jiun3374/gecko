// 3D 뷰어 장면 정렬 수학 (순수 함수, three.js 의존 없음 — node --test 로 검증)
//
// 서버 cameras.json(3DGS 표준): position = 카메라 중심, rotation = camera-to-world 3x3,
// 카메라 좌표계는 OpenCV(COLMAP) — x 오른쪽, y 아래, z 전방. 월드 방향은 임의(대개 +y가 아래).
// 뷰어(three.js)는 +y 위, 카메라는 −z를 본다.
//
// 테스트: test/web/scene_math.test.mjs

const add = (a, b) => [a[0] + b[0], a[1] + b[1], a[2] + b[2]];
const sub = (a, b) => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const mul = (a, s) => [a[0] * s, a[1] * s, a[2] * s];
const dot = (a, b) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const cross = (a, b) => [
  a[1] * b[2] - a[2] * b[1],
  a[2] * b[0] - a[0] * b[2],
  a[0] * b[1] - a[1] * b[0],
];
const norm = (a) => Math.sqrt(dot(a, a));
const normalize = (a) => {
  const n = norm(a);
  return n < 1e-12 ? [0, 0, 0] : mul(a, 1 / n);
};
const col = (R, j) => [R[0][j], R[1][j], R[2][j]];

export function percentile(values, p) {
  if (!values || values.length === 0) return null;
  const s = [...values].sort((x, y) => x - y);
  const idx = Math.min(s.length - 1, Math.max(0, Math.round(p * (s.length - 1))));
  return s[idx];
}

function median(values) {
  if (!values || values.length === 0) return null;
  const s = [...values].sort((x, y) => x - y);
  const m = s.length >> 1;
  return s.length % 2 ? s[m] : (s[m - 1] + s[m]) / 2;
}

/**
 * 카메라들의 '실제 위쪽'을 추정한다.
 * 사람은 폰을 똑바로 든 채 방을 돌며 찍으므로, 사진의 위쪽 축은 모든 카메라에서
 * 같은 월드 방향을 가리키고(평균 길이 ≈ 1), 오른쪽 축은 빙 돌며 상쇄된다(≈ 0).
 * - 똑바른 사진: 위 = −y
 * - 센서 방향(가로) 그대로 저장한 세로 촬영 사진: 위 = −x
 *   (안드로이드 후면 카메라 SENSOR_ORIENTATION 90° — 사진을 시계방향 90° 돌려야 똑바름)
 * 일관된 위쪽이 없으면 null.
 */
export function estimateUp(cams) {
  if (!cams || cams.length === 0) return null;
  let upY = [0, 0, 0];
  let upX = [0, 0, 0];
  for (const c of cams) {
    upY = sub(upY, col(c.rotation, 1));
    upX = sub(upX, col(c.rotation, 0));
  }
  const mY = norm(upY) / cams.length;
  const mX = norm(upX) / cams.length;
  if (Math.max(mY, mX) < 0.5) return null;
  return normalize(mY >= mX ? upY : upX);
}

/** 단위벡터 a를 b로 돌리는 쿼터니언 [x,y,z,w]. 정반대면 a에 수직인 축으로 180°. */
export function quatFromTo(a, b) {
  const u = normalize(a);
  const v = normalize(b);
  const d = dot(u, v);
  if (d > 1 - 1e-9) return [0, 0, 0, 1];
  if (d < -1 + 1e-9) {
    let axis = cross(u, [1, 0, 0]);
    if (norm(axis) < 1e-6) axis = cross(u, [0, 0, 1]);
    axis = normalize(axis);
    return [axis[0], axis[1], axis[2], 0];
  }
  const c = cross(u, v);
  const q = [c[0], c[1], c[2], 1 + d];
  const n = Math.sqrt(q[0] * q[0] + q[1] * q[1] + q[2] * q[2] + q[3] * q[3]);
  return q.map((x) => x / n);
}

export function rotateVec(q, v) {
  const qv = [q[0], q[1], q[2]];
  const t = mul(cross(qv, v), 2);
  return add(add(v, mul(t, q[3])), cross(qv, t));
}

/** three.js 카메라(−z 전방, +y 위) 기준 yaw(+y축 회전)와 pitch. */
export function yawPitchFromForward(f) {
  const n = normalize(f);
  // 수직 하향/상향 시 singularity(특이점) 방지를 위한 clamp 보정
  const pitchVal = Math.max(-1, Math.min(1, n[1]));
  const pitch = Math.asin(pitchVal);

  // 수직 시점(PIP Top-View)에서 n[0], n[2]가 0에 가까워질 때 yaw 연산 수치 안정화
  let yaw = 0;
  if (Math.abs(n[0]) > 1e-6 || Math.abs(n[2]) > 1e-6) {
    yaw = Math.atan2(-n[0], -n[2]);
  }
  return { yaw, pitch };
}

/**
 * 장면 정렬 정보.
 * @param cams cameras.json 배열
 * @param flip 축 반전 [sx, sy, sz] — 장면에 먼저 적용되는 스케일(수동 보정용)
 * @param offset 정렬 좌표에서 카메라 위치에서 뺄 값(서버가 모델만 옮긴 경우 보정, estimateCameraOffset)
 * @param up 서버 좌표의 '위쪽' 벡터를 알 때(예: COLMAP은 [0,-1,0]) 추정 대신 고정 사용. null이면 카메라로 추정
 * @returns {
 *   aligned, quaternion,             // 장면에 줄 회전(flip 다음에 적용)
 *   cams: [{position, forward}],     // 정렬된 월드 좌표
 *   eyeY, center, radius, step       // 눈높이, 방 중심(눈높이), 카메라 퍼짐 반경(90%), 인접 간격
 * }
 */
export function buildSceneFrame(cams, flip = [1, 1, 1], offset = [0, 0, 0], up = null) {
  const S = (v) => [v[0] * flip[0], v[1] * flip[1], v[2] * flip[2]];
  const valid = (cams || []).filter(
    (c) => c && Array.isArray(c.position) && Array.isArray(c.rotation),
  );
  const flipped = valid.map((c) => ({
    position: S(c.position),
    rotation: c.rotation.map((row, i) => row.map((x) => x * flip[i])),
  }));
  const upVec = up ? normalize([up[0] * flip[0], up[1] * flip[1], up[2] * flip[2]]) : estimateUp(flipped);
  const quaternion = upVec ? quatFromTo(upVec, [0, 1, 0]) : [0, 0, 0, 1];
  const out = flipped.map((c, i) => ({
    position: sub(rotateVec(quaternion, c.position), offset),
    forward: normalize(rotateVec(quaternion, col(c.rotation, 2))),
    // cameras.json 의 사진 이름 — views.json(start/path 의 name) 과 맞출 때 쓴다
    name: valid[i].img_name,
  }));

  if (out.length === 0) {
    return { aligned: false, quaternion, cams: [], eyeY: 0, center: [0, 0, 0], radius: 1, step: 0.25 };
  }
  const eyeY = median(out.map((c) => c.position[1]));
  const center = [
    median(out.map((c) => c.position[0])),
    eyeY,
    median(out.map((c) => c.position[2])),
  ];
  const horiz = out.map((c) =>
    Math.hypot(c.position[0] - center[0], c.position[2] - center[2]),
  );
  const steps = [];
  for (let i = 1; i < out.length; i++) {
    steps.push(norm(sub(out[i].position, out[i - 1].position)));
  }
  const radius = Math.max(percentile(horiz, 0.9) || 0, 1e-3);
  const step = median(steps.filter((s) => s > 1e-6)) || radius / 4;
  return { aligned: upVec !== null, quaternion, cams: out, eyeY, center, radius, step };
}

/**
 * 카메라 정보와 모델이 같은 좌표계인지 검사한다.
 * 맞다면 카메라 '앞'(OpenCV +z)에 모델 점이 '뒤'보다 확실히 많이 보인다.
 * 서버가 PLY만 옮기고(centered) cameras.json은 그대로 두면 앞뒤가 비슷해진다.
 * @returns {ok, front, back} front/back = 시야(±40°)에 든 점 비율 평균
 */
export function camerasMatchScene(cams, points, maxCams = 40, coneDeg = 40) {
  const valid = (cams || []).filter((c) => c && Array.isArray(c.position) && Array.isArray(c.rotation));
  if (valid.length === 0 || !points || points.length === 0) return { ok: false, front: 0, back: 0 };
  const coneCos = Math.cos((coneDeg * Math.PI) / 180);
  const stride = Math.max(1, Math.floor(valid.length / maxCams));
  let front = 0;
  let back = 0;
  let used = 0;
  for (let i = 0; i < valid.length; i += stride) {
    const c = valid[i];
    const f = normalize(col(c.rotation, 2));
    let nf = 0;
    let nb = 0;
    for (const q of points) {
      const v = sub(q, c.position);
      const d = norm(v);
      if (d < 1e-9) continue;
      const cosA = dot(v, f) / d;
      if (cosA > coneCos) nf++;
      else if (cosA < -coneCos) nb++;
    }
    front += nf / points.length;
    back += nb / points.length;
    used++;
  }
  front /= used;
  back /= used;
  return { ok: front >= 0.08 && front > back * 2, front, back };
}

/**
 * 걷기 모드 한 프레임 이동. 높이(y)는 유지한다.
 * @param pos [x,y,z]  @param yaw yawPitchFromForward 규약(0 = −z를 봄)
 * @param joy [jx, jy] −1~1, jy가 음수(위로 밀기)면 앞으로  @param speed 초당 이동 거리
 */
export function walkStep(pos, yaw, joy, speed, dt) {
  const forward = -joy[1];
  const strafe = joy[0];
  const f = [-Math.sin(yaw), -Math.cos(yaw)];
  const r = [Math.cos(yaw), -Math.sin(yaw)];
  const s = speed * dt;
  return [
    pos[0] + (f[0] * forward + r[0] * strafe) * s,
    pos[1],
    pos[2] + (f[1] * forward + r[1] * strafe) * s,
  ];
}

/**
 * 서버가 모델(PLY)만 평균 위치로 옮기고(centered) 카메라는 원래 좌표로 둔 경우,
 * 카메라에서 빼야 할 이동량을 찾는다. 회전(위쪽 방향)은 이동과 무관하므로 먼저 정렬해도 된다.
 * - 이미 맞으면(camerasMatchScene.ok) 0
 * - 아니면 '원래 모델 평균 ≈ 카메라 평균'에서 출발해, 카메라 시야 한가운데(±20°)에
 *   모델이 가장 많이 보이는 이동량을 3단계 격자로 좁혀 찾는다(넓은 시야로 재면 높이가 흐려짐).
 * cams와 points는 같은 좌표계여야 한다(rotation의 3열 = 전방).
 * @returns {ok, offset}
 */
export function estimateCameraOffset(cams, points) {
  const valid = (cams || []).filter((c) => c && Array.isArray(c.position) && Array.isArray(c.rotation));
  if (valid.length === 0 || !points || points.length === 0) return { ok: false, offset: [0, 0, 0] };
  const pts = points.length > 1500
    ? points.filter((_, i) => i % Math.ceil(points.length / 1500) === 0)
    : points;
  const camStride = Math.max(1, Math.floor(valid.length / 20));
  const probeCams = valid.filter((_, i) => i % camStride === 0);
  const shifted = (o) => probeCams.map((c) => ({ position: sub(c.position, o), rotation: c.rotation }));

  const asIs = camerasMatchScene(probeCams, pts);
  if (asIs.ok) return { ok: true, offset: [0, 0, 0] };

  const mean = (arr) => mul(arr.reduce((s, v) => add(s, v), [0, 0, 0]), 1 / arr.length);
  const camMean = mean(valid.map((c) => c.position));
  let best = sub(camMean, mean(pts));
  // 연속 점수: 시야 중심에 가까울수록 가중치↑(앞) − 뒤쪽 같은 가중치. 높이까지 구분된다.
  const coneCos = Math.cos((40 * Math.PI) / 180);
  const score = (o) => {
    let total = 0;
    for (const c of probeCams) {
      const p = sub(c.position, o);
      const f = normalize(col(c.rotation, 2));
      for (const q of pts) {
        const v = sub(q, p);
        const d = norm(v);
        if (d < 1e-9) continue;
        const cosA = dot(v, f) / d;
        if (cosA > coneCos) total += (cosA - coneCos) / (1 - coneCos);
        else if (cosA < -coneCos) total -= (-cosA - coneCos) / (1 - coneCos);
      }
    }
    return total / (probeCams.length * pts.length);
  };
  // 실제 카메라는 찍은 공간 안(또는 바로 옆)에 있다: 이동 후 카메라 중심이
  // 모델의 10~90% 범위(여유 20%) 안에 있어야 한다. 멀리 빼서 점수만 올리는 해를 막는다.
  const lo = [0, 1, 2].map((k) => percentile(pts.map((q) => q[k]), 0.1));
  const hi = [0, 1, 2].map((k) => percentile(pts.map((q) => q[k]), 0.9));
  const inside = (o) => {
    const c = sub(camMean, o);
    return [0, 1, 2].every((k) => {
      const m = (hi[k] - lo[k]) * 0.2;
      return c[k] >= lo[k] - m && c[k] <= hi[k] + m;
    });
  };
  let bestScore = inside(best) ? score(best) : -Infinity;
  const spread = Math.max(
    ...valid.map((c) => norm(sub(c.position, camMean))),
    1e-3,
  );
  let step = spread / 2;
  for (let level = 0; level < 3; level++) {
    const center = best;
    for (let i = -2; i <= 2; i++) {
      for (let j = -2; j <= 2; j++) {
        for (let k = -2; k <= 2; k++) {
          const o = add(center, [i * step, j * step, k * step]);
          if (!inside(o)) continue;
          const s = score(o);
          if (s > bestScore) {
            best = o;
            bestScore = s;
          }
        }
      }
    }
    step /= 2.5;
  }
  return { ok: camerasMatchScene(shifted(best), pts).ok, offset: best };
}

// ───── AR 공간(바닥·벽) → 모델 좌표 ─────
// 촬영 때 ARCore 가 찾은 바닥 높이·벽 선분(room.json)과 사진별 ARCore 위치(poses.json)를 저장해 두고,
// 같은 사진의 서버 카메라 위치(cameras.json → 정렬 후 frame.cams)와 짝지어 닮음 변환(크기·회전·이동)을 구한다.

/** 4×4 대칭 행렬의 가장 큰 고유값의 고유벡터(야코비). */
function largestEigenvector4(N) {
  const a = N.map((r) => r.slice());
  const v = [[1, 0, 0, 0], [0, 1, 0, 0], [0, 0, 1, 0], [0, 0, 0, 1]];
  for (let sweep = 0; sweep < 60; sweep++) {
    let off = 0;
    for (let p = 0; p < 4; p++) for (let q = p + 1; q < 4; q++) off += a[p][q] * a[p][q];
    if (off < 1e-20) break;
    for (let p = 0; p < 4; p++) {
      for (let q = p + 1; q < 4; q++) {
        if (Math.abs(a[p][q]) < 1e-15) continue;
        const theta = (a[q][q] - a[p][p]) / (2 * a[p][q]);
        const t = Math.sign(theta || 1) / (Math.abs(theta) + Math.sqrt(theta * theta + 1));
        const c = 1 / Math.sqrt(t * t + 1);
        const s = t * c;
        for (let k = 0; k < 4; k++) {
          const akp = a[k][p], akq = a[k][q];
          a[k][p] = c * akp - s * akq;
          a[k][q] = s * akp + c * akq;
        }
        for (let k = 0; k < 4; k++) {
          const apk = a[p][k], aqk = a[q][k];
          a[p][k] = c * apk - s * aqk;
          a[q][k] = s * apk + c * aqk;
        }
        for (let k = 0; k < 4; k++) {
          const vkp = v[k][p], vkq = v[k][q];
          v[k][p] = c * vkp - s * vkq;
          v[k][q] = s * vkp + c * vkq;
        }
      }
    }
  }
  let best = 0;
  for (let i = 1; i < 4; i++) if (a[i][i] > a[best][best]) best = i;
  return [v[0][best], v[1][best], v[2][best], v[3][best]];
}

function normalizeQ(q) {
  const l = Math.hypot(q[0], q[1], q[2], q[3]) || 1;
  return q.map((x) => x / l);
}

/**
 * 점 짝 src[i] → dst[i] 의 닮음 변환 dst ≈ s·R·src + t (Horn 사원수 방법).
 * @returns {s, q:[x,y,z,w], t, rms, spread} — rms 는 남은 오차, spread 는 dst 퍼짐(판단 기준)
 */
export function fitSimilarity(src, dst) {
  const n = Math.min(src.length, dst.length);
  if (n < 3) return null;
  const mean = (pts) => mul(pts.reduce((acc, p) => add(acc, p), [0, 0, 0]), 1 / n);
  const ms = mean(src.slice(0, n));
  const md = mean(dst.slice(0, n));
  const a = src.slice(0, n).map((p) => sub(p, ms));
  const b = dst.slice(0, n).map((p) => sub(p, md));
  const S = [[0, 0, 0], [0, 0, 0], [0, 0, 0]];
  for (let i = 0; i < n; i++) for (let r = 0; r < 3; r++) for (let c = 0; c < 3; c++) S[r][c] += a[i][r] * b[i][c];
  const [Sxx, Sxy, Sxz] = S[0];
  const [Syx, Syy, Syz] = S[1];
  const [Szx, Szy, Szz] = S[2];
  const N = [
    [Sxx + Syy + Szz, Syz - Szy, Szx - Sxz, Sxy - Syx],
    [Syz - Szy, Sxx - Syy - Szz, Sxy + Syx, Szx + Sxz],
    [Szx - Sxz, Sxy + Syx, -Sxx + Syy - Szz, Syz + Szy],
    [Sxy - Syx, Szx + Sxz, Syz + Szy, -Sxx - Syy + Szz],
  ];
  const e = largestEigenvector4(N); // [w, x, y, z]
  const q = normalizeQ([e[1], e[2], e[3], e[0]]);
  let num = 0;
  let den = 0;
  for (let i = 0; i < n; i++) {
    num += dot(b[i], rotateVec(q, a[i]));
    den += dot(a[i], a[i]);
  }
  if (den < 1e-12) return null;
  const s = num / den;
  const t = sub(md, mul(rotateVec(q, ms), s));
  let err = 0;
  let spread = 0;
  for (let i = 0; i < n; i++) {
    const p = add(mul(rotateVec(q, src[i]), s), t);
    const d = sub(p, dst[i]);
    err += dot(d, d);
    spread += dot(b[i], b[i]);
  }
  return { s, q, t, rms: Math.sqrt(err / n), spread: Math.sqrt(spread / n) };
}

export function applySimilarity(T, p) {
  return add(mul(rotateVec(T.q, p), T.s), T.t);
}

/**
 * 서버 카메라 ↔ ARCore 포즈 짝짓기.
 * 서버(gs_docker)는 업로드 순서대로 00000.jpg… 로 저장하고 frames 를 00001… 로 다시 매기므로
 * 숫자 이름 n 은 업로드 순번 n-1 이다. 숫자가 아니면 파일 이름(확장자 빼고)으로 맞춘다.
 * @param cams frame.cams ([{name, position}])
 * @param frames poses.json frames ([{upload_index, file_name, position, segment}])
 * @param segment room.json 의 segment(같은 ARCore 세션 좌표만 쓴다). null 이면 전부
 */
export function pairCamerasWithPoses(cams, frames, segment = null) {
  const byIndex = new Map();
  const byStem = new Map();
  for (const f of frames || []) {
    if (segment != null && f.segment !== segment) continue;
    if (Number.isInteger(f.upload_index)) byIndex.set(f.upload_index, f);
    if (f.file_name) byStem.set(String(f.file_name).replace(/\.[^.]+$/, ''), f);
  }
  const src = [];
  const dst = [];
  for (const c of cams || []) {
    if (c.name == null) continue;
    const name = String(c.name);
    const f = /^\d+$/.test(name) ? byIndex.get(parseInt(name, 10) - 1) : byStem.get(name);
    if (!f || !Array.isArray(f.position)) continue;
    src.push(f.position);
    dst.push(c.position);
  }
  return { src, dst };
}

/**
 * room.json(ARCore 좌표) → 모델 좌표의 바닥 높이·벽 선분(XZ). 짝이 부족하거나 오차가 크면 null.
 * @returns {floorY, walls: [[x0,z0,x1,z1]], scale, rmsRatio}
 */
export function roomToScene(room, cams, frames, { minPairs = 6, maxRmsRatio = 0.15 } = {}) {
  if (!room || !Array.isArray(room.walls)) return null;
  const { src, dst } = pairCamerasWithPoses(cams, frames, room.segment ?? null);
  if (src.length < minPairs) return null;
  const T = fitSimilarity(src, dst);
  if (!T || !(T.s > 0) || T.spread < 1e-9 || T.rms / T.spread > maxRmsRatio) return null;
  const fy = Number(room.floor_y);
  const floorY = Number.isFinite(fy) ? applySimilarity(T, [0, fy, 0])[1] : null;
  const y = Number.isFinite(fy) ? fy + 1 : 0;
  const walls = [];
  const floorPlanWalls = [];
  room.walls.forEach((w, i) => {
    if (!Array.isArray(w) || w.length !== 4 || !w.every(Number.isFinite)) return;
    const p0 = applySimilarity(T, [w[0], y, w[1]]);
    const p1 = applySimilarity(T, [w[2], y, w[3]]);
    if (Math.hypot(p1[0] - p0[0], p1[2] - p0[2]) < 1e-8) return;
    walls.push([p0[0], p0[2], p1[0], p1[2]]);
    const rawSource = room.wall_sources?.[i];
    // 옛 room.json에는 보완 윤곽도 섞여 있으므로 출처를 추정하지 않는다.
    const source = ['manual', 'ar', 'outline'].includes(rawSource) ? rawSource : 'legacy';
    const observed = source === 'manual' || source === 'ar';
    const alignment = Math.max(0, 1 - T.rms / T.spread);
    floorPlanWalls.push({
      x1: p0[0], z1: p0[2], x2: p1[0], z2: p1[2], source,
      confidence: (source === 'manual' ? 1 : source === 'ar' ? 0.85 : 0.3) * alignment,
      observed, inferred: !observed,
    });
  });
  return { floorY, walls, floorPlanWalls, scale: T.s, rmsRatio: T.rms / T.spread };
}

/** 원(반지름 r)이 벽 선분에 박히지 않게 밀어낸다(벽 따라 미끄러짐). pos 는 [x, y, z], walls 는 XZ 선분. */
export function collideWalls(pos, walls, r) {
  let x = pos[0];
  let z = pos[2];
  for (let iter = 0; iter < 3; iter++) {
    let moved = false;
    for (const [x0, z0, x1, z1] of walls || []) {
      const dx = x1 - x0;
      const dz = z1 - z0;
      const len2 = dx * dx + dz * dz;
      let k = len2 > 0 ? ((x - x0) * dx + (z - z0) * dz) / len2 : 0;
      k = Math.max(0, Math.min(1, k));
      const ex = x - (x0 + dx * k);
      const ez = z - (z0 + dz * k);
      const d = Math.hypot(ex, ez);
      if (d < r) {
        const len = Math.sqrt(len2 || 1);
        const nx = d > 1e-9 ? ex / d : -dz / len;
        const nz = d > 1e-9 ? ez / d : dx / len;
        x += nx * (r - d);
        z += nz * (r - d);
        moved = true;
      }
    }
    if (!moved) break;
  }
  return [x, pos[1], z];
}
