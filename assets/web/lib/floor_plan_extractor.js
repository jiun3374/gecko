import { mapProjection } from './floor_plan_presentation.js';
import { fitVerticalWallPlanes } from './wall_plane_fitter.js';
export { fitVerticalWallPlanes } from './wall_plane_fitter.js';

/**
 * 3DGS 스플랫 점군 기반 온디바이스 2D CAD 도면 추출 파이프라인
 *
 * 미터/모델 스케일 보정 → 공간 샘플링 → 높이 기둥/국소 방향 검증
 * → 수직 벽면 RANSAC/TLS 적합 → 관측 구간 분리 → AR/수동 벽 융합.
 */

const validPoint = (p, dimensions) => Array.isArray(p) && p.length >= dimensions
  && p.slice(0, dimensions).every(Number.isFinite);
const wallLength = (w) => Math.hypot(w.x2 - w.x1, w.z2 - w.z1);
const validWall = (w) => w && [w.x1, w.z1, w.x2, w.z2].every(Number.isFinite)
  && Number.isFinite(wallLength(w)) && wallLength(w) > 1e-8;
const positive = (value, fallback) => Number.isFinite(value) && value > 0 ? value : fallback;

/** 공간별 대표점을 남기고 주변 공간에도 점이 없는 고립 표본을 제외한다. */
export function prepareFloorPlanPoints(splats, voxelSize = 0.02, neighborSize = 0.08) {
  voxelSize = positive(voxelSize, 0.02);
  neighborSize = Math.max(voxelSize, positive(neighborSize, 0.08));
  const voxels = new Map();
  for (const p of splats || []) {
    if (!validPoint(p, 3)) continue;
    const key = p.map((v) => Math.floor(v / voxelSize)).slice(0, 3).join(',');
    if (!voxels.has(key)) voxels.set(key, p);
  }
  const cells = new Map();
  for (const p of voxels.values()) {
    const key = p.slice(0, 3).map((v) => Math.floor(v / neighborSize)).join(',');
    cells.set(key, (cells.get(key) || 0) + 1);
  }
  return [...voxels.values()].filter((p) => {
    const [x, y, z] = p.slice(0, 3).map((v) => Math.floor(v / neighborSize));
    let count = 0;
    for (let dx = -1; dx <= 1; dx++) {
      for (let dy = -1; dy <= 1; dy++) {
        for (let dz = -1; dz <= 1; dz++) {
          count += cells.get(`${x + dx},${y + dy},${z + dz}`) || 0;
          if (count >= 2) return true;
        }
      }
    }
    return false;
  });
}

/**
 * ① 바닥 높이(floorY) 기준 슬라이싱
 * @param {Array<[number, number, number]>} splats - 3D 점군 좌표 [[x, y, z], ...]
 * @param {number} floorY - 바닥 Y 좌표
 * @param {number} minH - 바닥 기준 최소 높이 (기본값: +0.8m)
 * @param {number} maxH - 바닥 기준 최대 높이 (기본값: +1.8m)
 * @returns {Array<[number, number]>} 2D 평면 점군 [[x, z], ...]
 */
export function sliceSplatsByHeight(splats, floorY = 0, minH = 0.8, maxH = 1.8) {
  if (!splats || splats.length === 0) return [];
  const minY = floorY + minH;
  const maxY = floorY + maxH;
  const out = [];

  for (let i = 0; i < splats.length; i++) {
    const p = splats[i];
    if (validPoint(p, 3)) {
      const y = p[1];
      if (y >= minY && y <= maxY) {
        out.push([p[0], p[2]]); // X, Z 평면 투영
      }
    }
  }
  return out;
}

/**
 * ② 2D 밀도 지도 생성 (Density Grid Mapping)
 * @param {Array<[number, number]>} points2D - 2D 점군 좌표 [[x, z], ...]
 * @param {number} cellSize - 격자 크기 (미터 단위, 기본값: 0.03m = 3cm)
 * @returns {Object} { grid, rows, cols, minX, minZ, maxX, maxZ, cellSize, maxCount }
 */
export function createDensityGrid(points2D, cellSize = 0.03) {
  cellSize = positive(cellSize, 0.03);
  points2D = (points2D || []).filter((p) => validPoint(p, 2));
  if (!points2D || points2D.length === 0) {
    return {
      grid: new Uint8Array(0),
      rows: 0,
      cols: 0,
      minX: 0,
      minZ: 0,
      maxX: 0,
      maxZ: 0,
      cellSize,
      maxCount: 0,
    };
  }

  let minX = Infinity, maxX = -Infinity;
  let minZ = Infinity, maxZ = -Infinity;

  for (let i = 0; i < points2D.length; i++) {
    const x = points2D[i][0];
    const z = points2D[i][1];
    if (x < minX) minX = x;
    if (x > maxX) maxX = x;
    if (z < minZ) minZ = z;
    if (z > maxZ) maxZ = z;
  }

  // 이상 좌표·큰 공간으로 WebView가 거대한 배열을 할당하지 않도록 제한한다.
  const maxCells = 1024 * 1024;
  const spanX = maxX - minX, spanZ = maxZ - minZ;
  if (!Number.isFinite(spanX) || !Number.isFinite(spanZ)) return createDensityGrid([], cellSize);
  while ((Math.ceil(spanX / cellSize) + 5) * (Math.ceil(spanZ / cellSize) + 5) > maxCells) {
    cellSize *= 2;
  }
  // 여백 부여 (패딩 2셀)
  const padding = cellSize * 2;
  minX -= padding;
  maxX += padding;
  minZ -= padding;
  maxZ += padding;

  const cols = Math.max(1, Math.ceil((maxX - minX) / cellSize));
  const rows = Math.max(1, Math.ceil((maxZ - minZ) / cellSize));

  const countGrid = new Uint32Array(rows * cols);
  let maxCount = 0;

  for (let i = 0; i < points2D.length; i++) {
    const x = points2D[i][0];
    const z = points2D[i][1];
    const c = Math.floor((x - minX) / cellSize);
    const r = Math.floor((z - minZ) / cellSize);

    if (c >= 0 && c < cols && r >= 0 && r < rows) {
      const idx = r * cols + c;
      countGrid[idx]++;
      if (countGrid[idx] > maxCount) {
        maxCount = countGrid[idx];
      }
    }
  }

  // 상위 밀도 95%에서 포화시키고 로그 정규화: 일부 고밀도 가구가 벽을 가리지 않게 한다.
  const occupiedCounts = Array.from(countGrid).filter((n) => n > 0).sort((a, b) => a - b);
  const densityCap = occupiedCounts[Math.floor((occupiedCounts.length - 1) * 0.95)] || 1;
  const grid = new Uint8Array(rows * cols);
  if (maxCount > 0) {
    for (let i = 0; i < countGrid.length; i++) {
      grid[i] = Math.round(Math.log1p(Math.min(countGrid[i], densityCap)) / Math.log1p(densityCap) * 255);
    }
  }

  return { grid, rows, cols, minX, minZ, maxX, maxZ, cellSize, maxCount };
}

/**
 * Canny 엣지 검출 (내장 JS 구현)
 */
function cannyEdgeDetector(gridData, lowThresh = 30, highThresh = 80) {
  const { grid, rows, cols } = gridData;
  if (rows < 3 || cols < 3) return new Uint8Array(rows * cols);

  const gx = new Int32Array(rows * cols);
  const gy = new Int32Array(rows * cols);
  const mag = new Float32Array(rows * cols);

  // 1. Sobel 필터 적용
  for (let r = 1; r < rows - 1; r++) {
    for (let c = 1; c < cols - 1; c++) {
      const idx = r * cols + c;

      const val00 = grid[(r - 1) * cols + (c - 1)];
      const val01 = grid[(r - 1) * cols + c];
      const val02 = grid[(r - 1) * cols + (c + 1)];
      const val10 = grid[r * cols + (c - 1)];
      const val12 = grid[r * cols + (c + 1)];
      const val20 = grid[(r + 1) * cols + (c - 1)];
      const val21 = grid[(r + 1) * cols + c];
      const val22 = grid[(r + 1) * cols + (c + 1)];

      const xGrad = -val00 + val02 - 2 * val10 + 2 * val12 - val20 + val22;
      const yGrad = -val00 - 2 * val01 - val02 + val20 + 2 * val21 + val22;

      gx[idx] = xGrad;
      gy[idx] = yGrad;
      mag[idx] = Math.hypot(xGrad, yGrad);
    }
  }

  // 2. 비최대 억제 (Non-Maximum Suppression) 및 임계값 적용
  const edges = new Uint8Array(rows * cols);

  for (let r = 1; r < rows - 1; r++) {
    for (let c = 1; c < cols - 1; c++) {
      const idx = r * cols + c;
      const m = mag[idx];

      if (m < lowThresh) continue;

      const x = gx[idx];
      const y = gy[idx];
      const angle = (Math.atan2(y, x) * 180) / Math.PI;
      const normAngle = (angle < 0 ? angle + 180 : angle) % 180;

      let n1 = 0, n2 = 0;

      if ((normAngle >= 0 && normAngle < 22.5) || normAngle >= 157.5) {
        n1 = mag[idx - 1];
        n2 = mag[idx + 1];
      } else if (normAngle >= 22.5 && normAngle < 67.5) {
        n1 = mag[(r - 1) * cols + (c + 1)];
        n2 = mag[(r + 1) * cols + (c - 1)];
      } else if (normAngle >= 67.5 && normAngle < 112.5) {
        n1 = mag[(r - 1) * cols + c];
        n2 = mag[(r + 1) * cols + c];
      } else {
        n1 = mag[(r - 1) * cols + (c - 1)];
        n2 = mag[(r + 1) * cols + (c + 1)];
      }

      if (m >= n1 && m >= n2) {
        if (m >= highThresh) {
          edges[idx] = 255;
        } else if (m >= lowThresh) {
          edges[idx] = 128; // 약한 엣지
        }
      }
    }
  }

  // 3. 강한 엣지에서 연결된 약한 엣지를 끝까지 추적(순회 방향과 무관).
  const queue = [];
  for (let i = 0; i < edges.length; i++) if (edges[i] === 255) queue.push(i);
  for (let head = 0; head < queue.length; head++) {
    const r = Math.floor(queue[head] / cols), c = queue[head] % cols;
    for (let dr = -1; dr <= 1; dr++) for (let dc = -1; dc <= 1; dc++) {
      const rr = r + dr, cc = c + dc;
      if (rr < 0 || rr >= rows || cc < 0 || cc >= cols) continue;
      const idx = rr * cols + cc;
      if (edges[idx] === 128) { edges[idx] = 255; queue.push(idx); }
    }
  }
  for (let i = 0; i < edges.length; i++) if (edges[i] !== 255) edges[i] = 0;

  return edges;
}

/**
 * 확률적 허프 변환 (Probabilistic Hough Line Transform)
 */
function probabilisticHoughLines(edges, rows, cols, options = {}) {
  const {
    threshold = 15,
    minLineLengthPixels = 10,
    maxLineGapPixels = 8,
    numAngles = 180,
  } = options;

  const edgePoints = [];
  for (let r = 0; r < rows; r++) {
    for (let c = 0; c < cols; c++) {
      if (edges[r * cols + c] === 255) {
        edgePoints.push({ r, c });
      }
    }
  }

  if (edgePoints.length === 0) return [];

  const sinTable = new Float32Array(numAngles);
  const cosTable = new Float32Array(numAngles);
  for (let i = 0; i < numAngles; i++) {
    const rad = (i * Math.PI) / numAngles;
    sinTable[i] = Math.sin(rad);
    cosTable[i] = Math.cos(rad);
  }

  const maxRho = Math.ceil(Math.hypot(rows, cols));
  const accumCols = numAngles;
  const accumRows = 2 * maxRho + 1;
  const accum = new Int32Array(accumRows * accumCols);

  const edgeMap = new Uint8Array(edges);

  // 동일 모델을 재로드해도 도면이 바뀌지 않도록 고정 시드로 섞는다.
  let seed = 0x12345678;
  for (let i = edgePoints.length - 1; i > 0; i--) {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    const j = Math.floor((seed / 4294967296) * (i + 1));
    const tmp = edgePoints[i];
    edgePoints[i] = edgePoints[j];
    edgePoints[j] = tmp;
  }

  const lines = [];

  for (let i = 0; i < edgePoints.length; i++) {
    if (lines.length >= 256) break;
    const { r, c } = edgePoints[i];
    if (edgeMap[r * cols + c] === 0) continue;

    let maxVal = 0;
    let maxAngleIdx = 0;

    for (let a = 0; a < numAngles; a++) {
      const rho = Math.round(c * cosTable[a] + r * sinTable[a]) + maxRho;
      const idx = rho * accumCols + a;
      accum[idx]++;
      if (accum[idx] > maxVal) {
        maxVal = accum[idx];
        maxAngleIdx = a;
      }
    }

    if (maxVal >= threshold) {
      // 선분 끝점 추적 (Walk Along Line)
      const a = maxAngleIdx;
      const dx = -sinTable[a];
      const dy = cosTable[a];

      let x0 = c, y0 = r;
      let x1 = c, y1 = r;

      // 정방향 추적
      let cx = c, cy = r;
      let gap = 0;
      while (true) {
        cx += dx;
        cy += dy;
        const ir = Math.round(cy);
        const ic = Math.round(cx);

        if (ir < 0 || ir >= rows || ic < 0 || ic >= cols) break;

        if (edgeMap[ir * cols + ic] === 255) {
          gap = 0;
          x1 = ic;
          y1 = ir;
        } else {
          gap++;
          if (gap > maxLineGapPixels) break;
        }
      }

      // 역방향 추적
      cx = c; cy = r;
      gap = 0;
      while (true) {
        cx -= dx;
        cy -= dy;
        const ir = Math.round(cy);
        const ic = Math.round(cx);

        if (ir < 0 || ir >= rows || ic < 0 || ic >= cols) break;

        if (edgeMap[ir * cols + ic] === 255) {
          gap = 0;
          x0 = ic;
          y0 = ir;
        } else {
          gap++;
          if (gap > maxLineGapPixels) break;
        }
      }

      const len = Math.hypot(x1 - x0, y1 - y0);
      if (len >= minLineLengthPixels) {
        lines.push({ c1: x0, r1: y0, c2: x1, r2: y1 });

        // 추적된 엣지 제거
        const steps = Math.ceil(len);
        for (let s = 0; s <= steps; s++) {
          const t = s / Math.max(1, steps);
          const ic = Math.round(x0 + t * (x1 - x0));
          const ir = Math.round(y0 + t * (y1 - y0));
          if (ir >= 0 && ir < rows && ic >= 0 && ic < cols) {
            edgeMap[ir * cols + ic] = 0;
          }
        }
      }
    }
  }

  return lines;
}

/**
 * ③ 컴퓨터 비전 기반 벽선 검출 (Line Extraction)
 * OpenCV.js가 연동되어 있으면 cv.HoughLinesP를 활용하고, 없으면 내장 Canny+HoughLinesP로 수행
 * @param {Object} gridData - createDensityGrid() 결과 객체
 * @param {Object} options - { minLineLength, maxLineGap, threshold }
 * @returns {Array<{ x1: number, z1: number, x2: number, z2: number }>} 월드 2D 벽선 좌표
 */
export function extractWallSegments(gridData, options = {}) {
  const {
    grid, rows, cols, minX, minZ, cellSize,
  } = gridData;

  if (!grid || rows < 3 || cols < 3) return [];

  const minLineLength = options.minLineLength ?? 0.4; // 미터 단위 (기본값: 40cm)
  const maxLineGap = options.maxLineGap ?? 0.3;       // 미터 단위 (기본값: 30cm)
  const threshold = options.threshold ?? 12;

  const minLineLengthPixels = Math.max(2, Math.round(minLineLength / cellSize));
  const maxLineGapPixels = Math.max(1, Math.round(maxLineGap / cellSize));

  let pixelLines = [];

  // OpenCV.js 가 활성화되어 있는 경우
  if (typeof window !== 'undefined' && window.cv && window.cv.HoughLinesP) {
    try {
      const cv = window.cv;
      const src = cv.matFromArray(rows, cols, cv.CV_8UC1, grid);
      const edges = new cv.Mat();
      const linesMat = new cv.Mat();

      cv.Canny(src, edges, 30, 80);
      cv.HoughLinesP(edges, linesMat, 1, Math.PI / 180, threshold, minLineLengthPixels, maxLineGapPixels);

      for (let i = 0; i < linesMat.rows; i++) {
        pixelLines.push({
          c1: linesMat.data32S[i * 4],
          r1: linesMat.data32S[i * 4 + 1],
          c2: linesMat.data32S[i * 4 + 2],
          r2: linesMat.data32S[i * 4 + 3],
        });
      }

      src.delete();
      edges.delete();
      linesMat.delete();
    } catch (err) {
      console.warn('[floor_plan_extractor] OpenCV.js error, falling back to JS implementation:', err);
      const edges = cannyEdgeDetector(gridData, 30, 80);
      pixelLines = probabilisticHoughLines(edges, rows, cols, {
        threshold,
        minLineLengthPixels,
        maxLineGapPixels,
      });
    }
  } else {
    // 100% 오프라인 내장 JS Canny + HoughLinesP 파이프라인
    const edges = cannyEdgeDetector(gridData, 30, 80);
    pixelLines = probabilisticHoughLines(edges, rows, cols, {
      threshold,
      minLineLengthPixels,
      maxLineGapPixels,
    });
  }

  // 격자 피셀 좌표 (col, row)를 실제 2D 월드 좌표 (x, z)로 변환
  const wallSegments = [];
  for (let i = 0; i < pixelLines.length; i++) {
    const l = pixelLines[i];
    const x1 = minX + l.c1 * cellSize;
    const z1 = minZ + l.r1 * cellSize;
    const x2 = minX + l.c2 * cellSize;
    const z2 = minZ + l.r2 * cellSize;

    wallSegments.push({ x1, z1, x2, z2 });
  }

  return wallSegments;
}

function wallBasis(w) {
  const length = wallLength(w);
  return { length, ux: (w.x2 - w.x1) / length, uz: (w.z2 - w.z1) / length };
}

/** b가 a와 같은 벽 방향이면 a 위로 투영한 구간을 반환한다. */
function alignedInterval(a, b, distance, angleDegrees, overlapOnly = false) {
  const { ux, uz } = wallBasis(a);
  const v = wallBasis(b);
  if (Math.abs(ux * v.ux + uz * v.uz) < Math.cos(angleDegrees * Math.PI / 180)) return null;
  const t1 = (b.x1 - a.x1) * ux + (b.z1 - a.z1) * uz;
  const t2 = (b.x2 - a.x1) * ux + (b.z2 - a.z1) * uz;
  const lo = Math.min(t1, t2), hi = Math.max(t1, t2);
  const targets = overlapOnly ? [Math.max(0, lo), Math.min(wallLength(a), hi)] : [lo, hi];
  for (const t of targets) {
    const f = (t - t1) / (t2 - t1);
    const x = b.x1 + (b.x2 - b.x1) * f, z = b.z1 + (b.z2 - b.z1) * f;
    if (Math.abs((x - a.x1) * uz - (z - a.z1) * ux) > distance) return null;
  }
  return [Math.min(t1, t2), Math.max(t1, t2)];
}

function subWall(w, lo, hi) {
  const { ux, uz } = wallBasis(w);
  return { ...w, x1: w.x1 + ux * lo, z1: w.z1 + uz * lo,
    x2: w.x1 + ux * hi, z2: w.z1 + uz * hi };
}

/** 같은 출처/확실성의 중복·인접 선만 합친다. 문처럼 큰 빈 구간은 잇지 않는다. */
export function mergeWallSegments(walls, options = {}) {
  const distance = options.distance ?? 0.08;
  const gap = options.gap ?? 0.06;
  const angle = options.angleDegrees ?? 5;
  const pending = (walls || []).filter(validWall).map((w) => ({ ...w }))
    .sort((a, b) => wallLength(b) - wallLength(a));
  const merged = [];
  while (pending.length) {
    let current = pending.shift();
    let changed = true;
    while (changed) {
      changed = false;
      for (let i = 0; i < pending.length; i++) {
        const w = pending[i];
        if (w.source !== current.source || !!w.inferred !== !!current.inferred) continue;
        const interval = alignedInterval(current, w, distance, angle);
        const length = wallLength(current);
        if (!interval || interval[0] > length + gap || interval[1] < -gap) continue;
        const joined = subWall(current, Math.min(0, interval[0]), Math.max(length, interval[1]));
        if (Number.isFinite(w.confidence)) joined.confidence = Math.min(current.confidence ?? 1, w.confidence);
        current = joined;
        pending.splice(i, 1);
        changed = true;
        break;
      }
    }
    merged.push(current);
  }
  return merged;
}

/** 정확한 기준 벽을 우선하고, 다른 출처는 기준 벽이 덮지 않는 구간만 보완한다. */
export function fuseFloorPlanWalls(extracted = [], references = [], unitsPerMeter = 1) {
  const unit = positive(unitsPerMeter, 1);
  const priority = (w) => w.source === 'manual' ? 100 : w.source === 'ar' ? 90
    : w.source === 'splat' ? (w.inferred ? 40 : 70) : w.source === 'legacy' ? 20 : 10;
  const ordered = [...references, ...extracted].filter(validWall)
    .map((w) => ({ ...w })).sort((a, b) => priority(b) - priority(a));
  const accepted = [];
  for (const wall of ordered) {
    let ranges = [[0, wallLength(wall)]];
    for (const other of accepted) {
      const sameSurfaceFamily = wall.method === 'surface-plane-ransac' && other.method === wall.method
        && wall.inferred === other.inferred && wall.planeNormal && other.planeNormal
        && Math.abs(wall.planeNormal.reduce((sum, value, k) => sum + value * other.planeNormal[k], 0))
          >= Math.cos(12 * Math.PI / 180);
      const interval = alignedInterval(wall, other, (sameSurfaceFamily ? 0.2 : 0.12) * unit,
        sameSurfaceFamily ? 10 : 5, true);
      if (!interval) continue;
      const next = [];
      for (const [lo, hi] of ranges) {
        if (interval[1] <= lo || interval[0] >= hi) next.push([lo, hi]);
        else {
          if (interval[0] > lo) next.push([lo, interval[0]]);
          if (interval[1] < hi) next.push([interval[1], hi]);
        }
      }
      ranges = next;
      if (!ranges.length) break;
    }
    for (const [lo, hi] of ranges) {
      if (hi - lo >= 0.08 * unit) accepted.push(subWall(wall, lo, hi));
    }
  }
  return mergeWallSegments(accepted, { distance: 0.06 * unit, gap: 0 })
    .filter((wall) => wall.method !== 'surface-plane-ransac' || wallLength(wall) >= 0.6 * unit);
}

/**
 * 길이 옵션은 미터 단위. unitsPerMeter는 AR 정합의 모델 단위/m이며 없으면 1.
 * 짧고 약한 후보는 candidateWalls에만 남긴다. 지지가 충분한 긴 추정 면은 점선으로 표시한다.
 */
export function extractFloorPlan(splats, floorY = 0, options = {}) {
  const unit = positive(options.unitsPerMeter, 1);
  const minH = (options.minH ?? 0.8) * unit;
  const maxH = (options.maxH ?? 1.8) * unit;
  const cellSize = positive(options.cellSize, 0.03) * unit;
  const pointsInBand = (splats || []).filter((p) => validPoint(p, 3)
    && p[1] >= floorY + minH && p[1] <= floorY + maxH);
  const points = prepareFloorPlanPoints(pointsInBand, cellSize / 2, cellSize * 3);
  const gridData = createDensityGrid(sliceSplatsByHeight(points, floorY, minH, maxH), cellSize);
  const fit = fitVerticalWallPlanes(points, floorY, options);
  const walls = fuseFloorPlanWalls(
    mergeWallSegments(fit.walls, { distance: 0.08 * unit, gap: 0 }),
    options.referenceWalls || [], unit,
  );
  return { walls, points2DCount: pointsInBand.length, filteredPointCount: points.length,
    candidateWalls: [...fit.walls, ...fit.uncertain], diagnostics: fit.diagnostics,
    gridData, unitsPerMeter: unit };
}

/**
 * ④ 2D PIP/도면 캔버스 벡터 CAD 렌더링
 * @param {HTMLCanvasElement} canvas - HTML5 Canvas 객체
 * @param {Array<{x1, z1, x2, z2}>} walls - 벽선 좌표 배열
 * @param {Array<{position: [number, number, number], forward: [number, number, number]}>} cams - 카메라 포즈
 * @param {[number, number, number]|null} userPos - 현재 사용자 3D 위치
 * @param {[number, number, number]|number|null} userForward - 현재 사용자 카메라 전방 벡터 [fx, fy, fz] 또는 yaw 각도
 * @param {Object} options - { theme, panX, panY, zoom }
 */
export function renderFloorPlanCanvas(canvas, walls = [], cams = [], userPos = null, userForward = null, options = {}) {
  if (!canvas) return;

  const rect = canvas.getBoundingClientRect();
  const dpr = (typeof window !== 'undefined' && window.devicePixelRatio) || 1;
  const width = Math.round((rect.width || 300) * dpr);
  const height = Math.round((rect.height || 300) * dpr);

  if (canvas.width !== width || canvas.height !== height) {
    canvas.width = width;
    canvas.height = height;
  }

  const ctx = canvas.getContext('2d');
  if (!ctx) return;

  const theme = options.theme ?? 'light';
  const isDark = theme === 'dark';

  const bgColor = isDark ? '#101827' : '#F5F5F5';
  const gridLineColor = isDark ? 'rgba(255,255,255,0.035)' : 'rgba(70,80,90,0.035)';
  const wallColor = isDark ? '#D6DCE5' : '#414952';
  const compact = !!options.compact;
  const camColor = isDark ? 'rgba(110,134,255,0.4)' : 'rgba(37,99,235,0.3)';
  const userColor = isDark ? '#F59E0B' : '#D97706';

  ctx.clearRect(0, 0, width, height);
  ctx.fillStyle = bgColor;
  ctx.fillRect(0, 0, width, height);

  const snapshot = options.snapshot;
  const unit = positive(options.unitsPerMeter, 1);
  const { angle, scale, origin, worldToCanvas } = mapProjection(walls, cams, snapshot, width, height, dpr, options);
  const bounds = snapshot?.bounds;
  const allX = walls.flatMap(w => [w.x1,w.x2]);
  const allZ = walls.flatMap(w => [w.z1,w.z2]);
  const minX = Math.min(-3*unit, bounds?.minX ?? 0, ...allX);
  const maxX = Math.max(3*unit, bounds?.maxX ?? 0, ...allX);
  const minZ = Math.min(-3*unit, bounds?.minZ ?? 0, ...allZ);
  const maxZ = Math.max(3*unit, bounds?.maxZ ?? 0, ...allZ);
  const rangeX = maxX-minX, rangeZ = maxZ-minZ;

  const displayMode = options.displayMode || 'overlay';
  if (snapshot?.image && displayMode !== 'plan') {
    const b = snapshot.bounds;
    const [x, y] = worldToCanvas(b.minX, b.minZ);
    ctx.save();
    ctx.globalAlpha = displayMode === 'image' ? 1 : Math.max(0, Math.min(1, options.imageOpacity ?? .4));
    const image = displayMode === 'image' || options.imageCleanup === false
      ? snapshot.image : (snapshot.softImage || snapshot.image);
    if (angle) {
      ctx.translate(origin[0],origin[1]);
      ctx.rotate(angle);
      ctx.drawImage(image,b.minX*scale,b.minZ*scale,(b.maxX-b.minX)*scale,(b.maxZ-b.minZ)*scale);
    } else {
      ctx.drawImage(image, x, y, (b.maxX - b.minX) * scale, (b.maxZ - b.minZ) * scale);
    }
    ctx.restore();
  }

  // 1. CAD 그리드 배경선 (1m 간격)
  ctx.save();
  ctx.strokeStyle = gridLineColor;
  ctx.lineWidth = 1 * dpr;

  // 확대 수준에 따라 배수를 조절하고 극단적인 공간에서도 반복 횟수를 제한한다.
  const gridStep = unit * Math.max(1, Math.ceil(Math.max(rangeX, rangeZ) / unit / 100));
  const startGridX = Math.floor(minX / gridStep - 2) * gridStep;
  const endGridX = Math.ceil(maxX / gridStep + 2) * gridStep;
  const startGridZ = Math.floor(minZ / gridStep - 2) * gridStep;
  const endGridZ = Math.ceil(maxZ / gridStep + 2) * gridStep;

  ctx.beginPath();
  for (let x = startGridX; x <= endGridX; x += gridStep) {
    const [p1x, p1y] = worldToCanvas(x, startGridZ);
    const [p2x, p2y] = worldToCanvas(x, endGridZ);
    ctx.moveTo(p1x, p1y);
    ctx.lineTo(p2x, p2y);
  }
  for (let z = startGridZ; z <= endGridZ; z += gridStep) {
    const [p1x, p1y] = worldToCanvas(startGridX, z);
    const [p2x, p2y] = worldToCanvas(endGridX, z);
    ctx.moveTo(p1x, p1y);
    ctx.lineTo(p2x, p2y);
  }
  if (!compact) ctx.stroke();
  ctx.restore();

  // 2. 2D CAD 벽선 (Wall Strokes) 렌더링
  if (walls && walls.length > 0 && (displayMode !== 'image' || !snapshot?.image)) {
    ctx.save();
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    for (const inferred of [true, false]) {
      const group = walls.filter((w) => !!w.inferred === inferred);
      if (!group.length) continue;
      ctx.setLineDash(inferred ? [6 * dpr, 5 * dpr] : []);
      ctx.globalAlpha = inferred ? 0.45 : 1;
      {
        ctx.strokeStyle = wallColor;
        ctx.lineWidth = (inferred ? 2.3 : (compact ? 3.6 : 4.2)) * dpr;
        ctx.beginPath();
        for (const w of group) {
          const [x1, y1] = worldToCanvas(w.x1, w.z1);
          const [x2, y2] = worldToCanvas(w.x2, w.z2);
          ctx.moveTo(x1, y1);
          ctx.lineTo(x2, y2);
        }
        ctx.stroke();
      }
    }
    ctx.restore();
  }

  ctx.save();
  ctx.fillStyle = isDark ? '#AAB5C5' : '#586174';
  ctx.font = `${Math.round(10 * dpr)}px sans-serif`;
  ctx.textBaseline = 'bottom';
  if (!compact) ctx.fillText(displayMode === 'image' && snapshot?.image ? '탑뷰 이미지' :
    (walls.length ? '점선: 추정 구간' : '확인된 벽면 없음'), 10 * dpr, height - 8 * dpr);
  ctx.restore();

  // 3. 촬영 동선 / 카메라 위치 (Waypoints) 매핑
  if (cams && cams.length > 0 && !compact) {
    ctx.save();
    // 카메라 이동 경로 선
    ctx.strokeStyle = camColor;
    ctx.lineWidth = 1.5 * dpr;
    ctx.setLineDash([4 * dpr, 4 * dpr]);
    ctx.beginPath();
    for (let i = 0; i < cams.length; i++) {
      const p = cams[i].position;
      if (p) {
        const [cx, cy] = worldToCanvas(p[0], p[2]);
        if (i === 0) ctx.moveTo(cx, cy);
        else ctx.lineTo(cx, cy);
      }
    }
    ctx.stroke();
    ctx.setLineDash([]);

    // 카메라 포인트 점
    ctx.fillStyle = camColor;
    for (let i = 0; i < cams.length; i++) {
      const p = cams[i].position;
      if (p) {
        const [cx, cy] = worldToCanvas(p[0], p[2]);
        ctx.beginPath();
        ctx.arc(cx, cy, 3 * dpr, 0, Math.PI * 2);
        ctx.fill();
      }
    }
    ctx.restore();
  }

  // 4. 현재 사용자 위치 및 실시간 시야각(FOV Cone) 매핑
  if (userPos) {
    ctx.save();
    const [ux, uy] = worldToCanvas(userPos[0], userPos[2]);

    // 2D Canvas 방향 각도 연산
    let centerAngle = 0;
    if (Array.isArray(userForward) && userForward.length >= 3) {
      const fx = userForward[0];
      const fz = userForward[2];
      if (Math.abs(fx) > 1e-6 || Math.abs(fz) > 1e-6) {
        centerAngle = Math.atan2(fz, fx);
      }
    } else if (typeof userForward === 'number') {
      centerAngle = userForward - Math.PI / 2;
    }

    centerAngle += angle;

    // 시야각 부채꼴 (FOV Cone)
    const fov = (55 * Math.PI) / 180; // 55도 FOV
    const coneDist = 24 * dpr;
    const startAngle = centerAngle - fov / 2;
    const endAngle = centerAngle + fov / 2;

    ctx.fillStyle = isDark ? 'rgba(245, 158, 11, 0.25)' : 'rgba(217, 119, 6, 0.2)';
    ctx.strokeStyle = isDark ? 'rgba(245, 158, 11, 0.6)' : 'rgba(217, 119, 6, 0.5)';
    ctx.lineWidth = 1 * dpr;

    ctx.beginPath();
    ctx.moveTo(ux, uy);
    ctx.arc(ux, uy, coneDist, startAngle, endAngle);
    ctx.closePath();
    ctx.fill();
    ctx.stroke();

    // 전방 시선 방향 화살표 가이드선
    const dirX = ux + Math.cos(centerAngle) * (coneDist * 1.15);
    const dirY = uy + Math.sin(centerAngle) * (coneDist * 1.15);
    ctx.strokeStyle = userColor;
    ctx.lineWidth = 2 * dpr;
    ctx.beginPath();
    ctx.moveTo(ux, uy);
    ctx.lineTo(dirX, dirY);
    ctx.stroke();

    // 사용자 위치 아이콘
    ctx.fillStyle = userColor;
    ctx.strokeStyle = isDark ? '#101827' : '#FFFFFF';
    ctx.lineWidth = 2 * dpr;

    ctx.beginPath();
    ctx.arc(ux, uy, 6 * dpr, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();

    ctx.restore();
  }

  // 5. 북쪽(North -Z) 방위각 나침반 (Compass Badge)
  ctx.save();
  const badgeRadius = 14 * dpr;
  // CSS 픽셀 좌표. 전체화면은 Flutter 닫기 버튼 아래, 미니맵은 기존 우상단.
  const margin = 10 * dpr;
  const wantedX = Number.isFinite(options.compassCenterX)
    ? options.compassCenterX * dpr : width - badgeRadius - margin;
  const wantedY = Number.isFinite(options.compassTop)
    ? options.compassTop * dpr + badgeRadius : badgeRadius + margin;
  const badgeX = Math.max(badgeRadius + margin, Math.min(width - badgeRadius - margin, wantedX));
  const badgeY = Math.max(badgeRadius + margin, Math.min(height - badgeRadius - margin, wantedY));

  // 배경 원
  ctx.fillStyle = isDark ? 'rgba(16, 24, 39, 0.75)' : 'rgba(255, 255, 255, 0.85)';
  ctx.strokeStyle = isDark ? 'rgba(255, 255, 255, 0.2)' : 'rgba(0, 0, 0, 0.15)';
  ctx.lineWidth = 1 * dpr;
  ctx.beginPath();
  ctx.arc(badgeX, badgeY, badgeRadius, 0, Math.PI * 2);
  ctx.fill();
  ctx.stroke();

  // Rotate only the arrow; the badge and label stay upright and anchored.
  const compassPoint = (x,y) => [badgeX+Math.cos(angle)*x-Math.sin(angle)*y,
    badgeY+Math.sin(angle)*x+Math.cos(angle)*y];
  ctx.fillStyle = isDark ? '#F87171' : '#DC2626';
  ctx.beginPath();
  ctx.moveTo(...compassPoint(0,-badgeRadius*.7));
  ctx.lineTo(...compassPoint(-badgeRadius*.35,badgeRadius*.2));
  ctx.lineTo(...compassPoint(badgeRadius*.35,badgeRadius*.2));
  ctx.closePath();
  ctx.fill();

  // 'N' 텍스트
  ctx.fillStyle = isDark ? '#E6EAF0' : '#1A1A1A';
  ctx.font = `bold ${Math.round(8 * dpr)}px sans-serif`;
  ctx.textAlign = 'center';
  ctx.textBaseline = 'top';
  ctx.fillText('N', badgeX, badgeY + badgeRadius * 0.25);

  ctx.restore();
}
