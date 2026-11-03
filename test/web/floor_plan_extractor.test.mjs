import { renderFloorPlanCanvas } from '../../assets/web/lib/floor_plan_view.js';
// 실행: node --test test/web/floor_plan_extractor.test.mjs
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  sliceSplatsByHeight,
  createDensityGrid,
  extractFloorPlan,
  prepareFloorPlanPoints,
  mergeWallSegments,
  fuseFloorPlanWalls,
} from '../../assets/web/lib/floor_plan_extractor.js';

test('sliceSplatsByHeight: 바닥 높이 기준 지정 구간(0.8m ~ 1.8m) 점군만 필터링', () => {
  const floorY = 0.0;
  const splats = [
    [0.0, 0.2, 0.0],  // 바닥 가구/잡음 (y=0.2m) -> 제외
    [1.0, 1.2, 2.0],  // 벽 높이 (y=1.2m) -> 포함 [1.0, 2.0]
    [2.0, 1.5, -1.0], // 벽 높이 (y=1.5m) -> 포함 [2.0, -1.0]
    [0.0, 2.5, 0.0],  // 천장 잡음 (y=2.5m) -> 제외
  ];

  const filtered = sliceSplatsByHeight(splats, floorY, 0.8, 1.8);

  assert.equal(filtered.length, 2);
  assert.deepEqual(filtered[0], [1.0, 2.0]);
  assert.deepEqual(filtered[1], [2.0, -1.0]);
});

function wallSamples({ scale = 1, heights = [0.9, 1.3, 1.7], z = 0, from = -2, to = 2 } = {}) {
  const points = [];
  for (let i = 0; i <= Math.round((to - from) / 0.025); i++) {
    for (const y of heights) points.push([(from + i * 0.025) * scale, y * scale, z * scale]);
  }
  return points;
}

test('다중 높이: 지지되는 벽을 대표선 하나로 표시하고 한 높이의 가구는 제외', () => {
  const points = [...wallSamples(), ...wallSamples({ heights: [1.1], z: 2 })];
  const { walls } = extractFloorPlan(points);
  const wall = walls.filter((w) => Math.abs(w.z1) < 0.15 && Math.abs(w.z2) < 0.15);
  const furniture = walls.filter((w) => Math.abs(w.z1 - 2) < 0.15 && Math.abs(w.z2 - 2) < 0.15);
  assert.ok(wall.some((w) => !w.inferred && w.heightSupport >= 2));
  assert.equal(wall.length, 1);
  assert.equal(furniture.length, 0);
});

test('미터 보정: 모델 크기가 달라도 같은 실제 벽을 같은 위치에 추출', () => {
  const base = extractFloorPlan(wallSamples());
  assert.ok(base.walls.some((w) => !w.inferred));
  for (const scale of [0.25, 3]) {
    const scaled = extractFloorPlan(wallSamples({ scale }), 0, { unitsPerMeter: scale });
    assert.equal(scaled.filteredPointCount, base.filteredPointCount);
    assert.equal(scaled.walls.length, base.walls.length);
    for (let i = 0; i < base.walls.length; i++) {
      for (const key of ['x1', 'z1', 'x2', 'z2']) {
        assert.ok(Math.abs(scaled.walls[i][key] / scale - base.walls[i][key]) < 0.04);
      }
    }
  }
});

test('높이 구간 경계에 걸친 얇은 상판도 벽으로 표시하지 않는다', () => {
  const { walls } = extractFloorPlan(wallSamples({ heights: [1.12, 1.15] }));
  assert.equal(walls.length, 0);
});

test('전처리: 중복점·고립점·유효하지 않은 좌표 제외', () => {
  const points = [[0, 1, 0], [0.04, 1, 0], [0, 1, 0], [900, 1, 900], [NaN, 1, 0], null];
  assert.deepEqual(prepareFloorPlanPoints(points), [[0, 1, 0], [0.04, 1, 0]]);
});

test('밀도 지도: 한 위치의 과밀점이 희박한 벽의 밝기를 낮추지 않는다', () => {
  const points = Array.from({ length: 50 }, (_, i) => [i * 0.1, 0]);
  points.push(...Array.from({ length: 10000 }, () => [2, 2]));
  const grid = createDensityGrid(points);
  const c = Math.floor((0.5 - grid.minX) / grid.cellSize);
  const r = Math.floor((0 - grid.minZ) / grid.cellSize);
  assert.ok(grid.grid[r * grid.cols + c] > 200);
});

test('밀도 지도: 큰 좌표 범위와 invalid 좌표에서도 격자 메모리 제한', () => {
  const data = createDensityGrid([[0, 0], [1000000, 0], [Infinity, 1]], 0.03);
  assert.ok(data.grid.length <= 1024 * 1024);
  assert.ok(data.cellSize > 0.03);
  assert.equal(createDensityGrid([[NaN, 0]]).grid.length, 0);
});

test('선분 병합: 중복과 짧은 틈만 합치고 문 크기의 틈·다른 방향은 보존', () => {
  const walls = [
    { x1: 0, z1: 0, x2: 1, z2: 0 },
    { x1: 0.5, z1: 0.02, x2: 1.5, z2: 0.02 },
    { x1: 1.54, z1: 0, x2: 2, z2: 0 },
    { x1: 3, z1: 0, x2: 4, z2: 0 },
    { x1: 0, z1: 0, x2: 0, z2: 2 },
  ];
  const result = mergeWallSegments(walls);
  assert.equal(result.length, 3);
  assert.ok(result.some((w) => Math.abs(w.x1) < 0.01 && Math.abs(w.x2 - 2) < 0.01));
  assert.ok(result.some((w) => w.x1 === 3 && w.x2 === 4));
});

test('AR 융합: 정확한 기준 벽은 유지하고 스플랫의 겹치지 않는 연장부는 보존', () => {
  const ar = { x1: 0, z1: 0, x2: 2, z2: 0, source: 'ar', observed: true, inferred: false, confidence: 0.85 };
  const splat = { x1: -1, z1: 0.04, x2: 3, z2: 0.04, source: 'splat', inferred: false };
  const outline = { x1: 0, z1: 0, x2: 2, z2: 0, source: 'outline', inferred: true };
  const result = fuseFloorPlanWalls([splat], [outline, ar]);
  assert.deepEqual(result.find((w) => w.source === 'ar'), ar);
  assert.equal(result.filter((w) => w.source === 'splat').length, 2);
  assert.equal(result.filter((w) => w.source === 'outline').length, 0);
});

test('스플랫이 비어도 AR 벽과 옛 파일의 추정 상태를 유지', () => {
  const referenceWalls = [
    { x1: 0, z1: 0, x2: 2, z2: 0, source: 'manual', inferred: false },
    { x1: 0, z1: 2, x2: 2, z2: 2, source: 'legacy', inferred: true },
  ];
  const result = extractFloorPlan([], 0, { referenceWalls });
  assert.equal(result.walls.length, 2);
  assert.equal(result.walls.find((w) => w.source === 'legacy').inferred, true);
});

test('높이 검증: 문 크기의 빈 구간은 벽으로 채우지 않는다', () => {
  const points = [...wallSamples({ from: -2, to: -0.6 }), ...wallSamples({ from: 0.6, to: 2 })];
  const { walls } = extractFloorPlan(points);
  assert.ok(walls.length >= 2);
  assert.ok(walls.every((w) => !(Math.min(w.x1, w.x2) < -0.4 && Math.max(w.x1, w.x2) > 0.4)));
});

test('같은 점군에서 벽 추출 결과는 재실행해도 동일', () => {
  const points = wallSamples();
  assert.deepEqual(extractFloorPlan(points).walls, extractFloorPlan(points).walls);
});

test('평면 적합: 흔들리는 스플랫과 산발 잡음에서도 같은 벽을 한 선으로 정리', () => {
  let seed = 42;
  const random = () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296; };
  const points = wallSamples().map(([x, y, z]) => [x + (random() - 0.5) * 0.015,
    y + (random() - 0.5) * 0.015, z + (random() - 0.5) * 0.015]);
  for (let i = 0; i < 300; i++) points.push([(random() - 0.5) * 6, 0.8 + random(), (random() - 0.5) * 6]);
  const { walls } = extractFloorPlan(points);
  assert.equal(walls.length, 1);
  assert.ok(Math.hypot(walls[0].x2 - walls[0].x1, walls[0].z2 - walls[0].z1) > 3.7);
  assert.ok(walls[0].residual < 0.02);
});

test('서로 떨어진 평행 벽은 중복으로 제거하지 않는다', () => {
  const { walls } = extractFloorPlan([...wallSamples(), ...wallSamples({ z: 0.35 })]);
  assert.equal(walls.length, 2);
  const offsets = walls.map((w) => (w.z1 + w.z2) / 2).sort((a, b) => a - b);
  assert.ok(Math.abs(offsets[0]) < 0.03);
  assert.ok(Math.abs(offsets[1] - 0.35) < 0.03);
});

test('사선 벽을 수평·수직으로 강제하지 않는다', () => {
  const angle = 33 * Math.PI / 180;
  const diagonal = wallSamples().map(([x, y, z]) => [x * Math.cos(angle), y, 3 + x * Math.sin(angle)]);
  const { walls } = extractFloorPlan([...wallSamples(), ...diagonal]);
  assert.equal(walls.length, 2);
  assert.ok(walls.some((w) => Math.abs(Math.abs(Math.atan2(w.z2 - w.z1, w.x2 - w.x1)) % Math.PI - angle) < 0.02
    || Math.abs(Math.abs(Math.atan2(w.z2 - w.z1, w.x2 - w.x1)) - (Math.PI - angle)) < 0.02));
});

test('벽과 같은 평면의 단일 높이 꼬리가 관측된 벽 끝을 늘리지 않는다', () => {
  const { walls } = extractFloorPlan([...wallSamples(), ...wallSamples({ from: 2.05, to: 3.5, heights: [1.3] })]);
  assert.equal(walls.length, 1);
  assert.ok(Math.max(walls[0].x1, walls[0].x2) < 2.12);
});

test('3차원 공간을 채우는 임의 잡음에는 벽면을 만들어 내지 않는다', () => {
  let seed = 17;
  const random = () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296; };
  const points = Array.from({ length: 2000 }, () => [(random() - 0.5) * 4, 0.8 + random(), (random() - 0.5) * 4]);
  assert.equal(extractFloorPlan(points).walls.length, 0);
});

test('Canvas: 추정 벽은 점선, 관측 벽은 실선으로 그린다', () => {
  let dash = [];
  const strokes = [];
  const ctx = {
    clearRect() {}, fillRect() {}, fillText() {}, save() {}, restore() {},
    beginPath() {}, closePath() {}, moveTo() {}, lineTo() {}, arc() {}, fill() {},
    setLineDash(value) { dash = value; },
    stroke() { strokes.push({ dash: [...dash], alpha: this.globalAlpha }); },
  };
  const canvas = { width: 300, height: 300, getBoundingClientRect: () => ({ width: 300, height: 300 }),
    getContext: () => ctx };
  renderFloorPlanCanvas(canvas, [
    { x1: 0, z1: 0, x2: 2, z2: 0, inferred: true },
    { x1: 0, z1: 2, x2: 2, z2: 2, inferred: false },
  ]);
  assert.ok(strokes.some((s) => s.dash.length > 0 && s.alpha < 1));
  assert.ok(strokes.some((s) => s.dash.length === 0 && s.alpha === 1));
});

test('Canvas: 전체화면 나침반은 전달된 헤더 아래에 놓이고 미니맵은 기존 위치 유지', () => {
  const arcs = [];
  const ctx = {
    clearRect() {}, fillRect() {}, fillText() {}, save() {}, restore() {},
    beginPath() {}, closePath() {}, moveTo() {}, lineTo() {}, fill() {}, stroke() {}, setLineDash() {},
    arc(...args) { arcs.push(args); },
  };
  const canvas = { width: 400, height: 800, getBoundingClientRect: () => ({ width: 400, height: 800 }),
    getContext: () => ctx };
  renderFloorPlanCanvas(canvas, [], [], null, null, { compassCenterX: 363, compassTop: 90 });
  assert.deepEqual(arcs.pop().slice(0, 3), [363, 104, 14]);
  renderFloorPlanCanvas(canvas);
  assert.deepEqual(arcs.pop().slice(0, 3), [376, 24, 14]);
  renderFloorPlanCanvas(canvas, [], [], null, null, { compassCenterX: 900, compassTop: 1000 });
  assert.deepEqual(arcs.pop().slice(0, 3), [376, 776, 14], '회전 직후 좌표라도 화면 밖으로 나가지 않음');
});

test('createDensityGrid: 2D 점군을 입력받아 격자 밀도 지도 생성', () => {
  const points2D = [];
  // 0.0 ~ 2.0m 구간에 점 10개 배치
  for (let i = 0; i < 10; i++) {
    points2D.push([i * 0.2, 0.0]);
  }

  const gridData = createDensityGrid(points2D, 0.05);

  assert.ok(gridData.rows > 0);
  assert.ok(gridData.cols > 0);
  assert.ok(gridData.grid instanceof Uint8Array);
  assert.ok(gridData.maxCount > 0);
});

test('extractFloorPlan: 사각형 방의 다중 높이 점군에서 네 벽을 각각 한 선으로 복원', () => {
  const splats = [];
  const floorY = 0.0;

  // 4m x 3m 방 벽면 점군 생성 (x: -2 ~ 2, z: -1.5 ~ 1.5, y: 1.2)
  // 1. 남쪽 벽 (z = -1.5, x = -2 ~ 2)
  for (let x = -2.0; x <= 2.0; x += 0.05) {
    splats.push([x, 1.2, -1.5]);
  }
  // 2. 북쪽 벽 (z = 1.5, x = -2 ~ 2)
  for (let x = -2.0; x <= 2.0; x += 0.05) {
    splats.push([x, 1.2, 1.5]);
  }
  // 3. 서쪽 벽 (x = -2.0, z = -1.5 ~ 1.5)
  for (let z = -1.5; z <= 1.5; z += 0.05) {
    splats.push([-2.0, 1.2, z]);
  }
  // 4. 동쪽 벽 (x = 2.0, z = -1.5 ~ 1.5)
  for (let z = -1.5; z <= 1.5; z += 0.05) {
    splats.push([2.0, 1.2, z]);
  }

  const surfaces = [...splats, ...splats.map(([x, , z]) => [x, 0.9, z]), ...splats.map(([x, , z]) => [x, 1.7, z])];
  const result = extractFloorPlan(surfaces, floorY, {
    minH: 0.8,
    maxH: 1.8,
    cellSize: 0.03,
    minLineLength: 0.5,
    maxLineGap: 0.4,
    threshold: 8,
  });

  assert.ok(result.points2DCount > 100);
  assert.equal(result.walls.length, 4, `추출된 벽선 개수: ${result.walls.length}`);

  // 추출된 벽선이 정상적인 좌표 범위 내에 있는지 검증
  for (const wall of result.walls) {
    assert.ok(Number.isFinite(wall.x1));
    assert.ok(Number.isFinite(wall.z1));
    assert.ok(Number.isFinite(wall.x2));
    assert.ok(Number.isFinite(wall.z2));
  }
});

test('renderFloorPlanCanvas: 3D 전방 벡터 및 나침반 바콘 렌더링 검증', () => {
  const mockContext = {
    clearRect: () => {},
    fillRect: () => {},
    fillText: () => {},
    save: () => {},
    restore: () => {},
    beginPath: () => {},
    closePath: () => {},
    moveTo: () => {},
    lineTo: () => {},
    arc: () => {},
    stroke: () => {},
    fill: () => {},
    setLineDash: () => {},
  };

  const mockCanvas = {
    getBoundingClientRect: () => ({ width: 300, height: 300 }),
    width: 300,
    height: 300,
    getContext: () => mockContext,
  };

  const walls = [
    { x1: -2, z1: -1.5, x2: 2, z2: -1.5 },
    { x1: 2, z1: -1.5, x2: 2, z2: 1.5 },
  ];
  const cams = [
    { position: [0, 1.2, 0], forward: [0, 0, -1] },
  ];

  // 1. 3D 전방 벡터 [fx, fy, fz] 넘겼을 때 검증
  assert.doesNotThrow(() => {
    renderFloorPlanCanvas(mockCanvas, walls, cams, [0, 1.2, 0], [0, 0, -1], { theme: 'dark' });
  });

  // 2. 동쪽 바라보는 전방 벡터 [1, 0, 0] 검증
  assert.doesNotThrow(() => {
    renderFloorPlanCanvas(mockCanvas, walls, cams, [0, 1.2, 0], [1, 0, 0], { theme: 'light' });
  });

  // 3. 레거시 userYaw (숫자) 넘겼을 때 호환 검증
  assert.doesNotThrow(() => {
    renderFloorPlanCanvas(mockCanvas, walls, cams, [0, 1.2, 0], 1.57, { theme: 'dark' });
  });
});
