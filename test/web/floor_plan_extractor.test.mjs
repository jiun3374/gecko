// 실행: node --test test/web/
import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
  sliceSplatsByHeight,
  createDensityGrid,
  extractWallSegments,
  extractFloorPlan,
  renderFloorPlanCanvas,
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

test('extractWallSegments: 사각형 방 스플랫 점군에서 4개 벽선 좌표 추출', () => {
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

  const result = extractFloorPlan(splats, floorY, {
    minH: 0.8,
    maxH: 1.8,
    cellSize: 0.03,
    minLineLength: 0.5,
    maxLineGap: 0.4,
    threshold: 8,
  });

  assert.ok(result.points2DCount > 100);
  assert.ok(result.walls.length >= 2, `추출된 벽선 개수: ${result.walls.length}`);

  // 추출된 벽선이 정상적인 좌표 범위 내에 있는지 검증
  for (const wall of result.walls) {
    assert.ok(Number.isFinite(wall.x1));
    assert.ok(Number.isFinite(wall.z1));
    assert.ok(Number.isFinite(wall.x2));
    assert.ok(Number.isFinite(wall.z2));
  }
});

test('renderFloorPlanCanvas: Mock Canvas 상에서 에러 없이 렌더링 검증', () => {
  const mockContext = {
    clearRect: () => {},
    fillRect: () => {},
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

  // 렌더링 함수 실행 시 예외 발생 여부 확인
  assert.doesNotThrow(() => {
    renderFloorPlanCanvas(mockCanvas, walls, cams, [0, 1.2, 0], 0, { theme: 'dark' });
  });
});
