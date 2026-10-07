/**
 * 3DGS 스플랫 점군 기반 온디바이스 2D CAD 도면 추출 파이프라인
 *
 * 1. Height Slicing (높이 필터링 및 2D 투영)
 * 2. Density Grid Mapping (2D 밀도 지도 및 이진화 전처리)
 * 3. Line Extraction (Canny Edge Detection & Probabilistic Hough Line Transform)
 * 4. Vector CAD Canvas Rendering (CAD 스타일 도면 및 카메라/시야각 매핑)
 */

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
    if (p && p.length >= 3) {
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

  // Uint8Array 2D 밀도 맵 정규화 [0, 255]
  const grid = new Uint8Array(rows * cols);
  if (maxCount > 0) {
    for (let i = 0; i < countGrid.length; i++) {
      grid[i] = Math.min(255, Math.round((countGrid[i] / maxCount) * 255));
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

  // 3. 이력 연결 (Hysteresis)
  for (let r = 1; r < rows - 1; r++) {
    for (let c = 1; c < cols - 1; c++) {
      const idx = r * cols + c;
      if (edges[idx] === 128) {
        const hasStrong =
          edges[(r - 1) * cols + (c - 1)] === 255 ||
          edges[(r - 1) * cols + c] === 255 ||
          edges[(r - 1) * cols + (c + 1)] === 255 ||
          edges[r * cols + (c - 1)] === 255 ||
          edges[r * cols + (c + 1)] === 255 ||
          edges[(r + 1) * cols + (c - 1)] === 255 ||
          edges[(r + 1) * cols + c] === 255 ||
          edges[(r + 1) * cols + (c + 1)] === 255;

        edges[idx] = hasStrong ? 255 : 0;
      }
    }
  }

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

  // Edge 점들을 무작위 순서로 순회하며 직선 검출
  for (let i = edgePoints.length - 1; i > 0; i--) {
    const j = Math.floor(Math.random() * (i + 1));
    const tmp = edgePoints[i];
    edgePoints[i] = edgePoints[j];
    edgePoints[j] = tmp;
  }

  const lines = [];

  for (let i = 0; i < edgePoints.length; i++) {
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

/**
 * 전체 2D 도면 추출 통합 함수
 * @param {Array<[number, number, number]>} splats - 3DGS 점군 데이터
 * @param {number} floorY - 바닥 높이
 * @param {Object} options - { minH, maxH, cellSize, minLineLength, maxLineGap, threshold }
 */
export function extractFloorPlan(splats, floorY = 0, options = {}) {
  const minH = options.minH ?? 0.8;
  const maxH = options.maxH ?? 1.8;
  const cellSize = options.cellSize ?? 0.03;

  const points2D = sliceSplatsByHeight(splats, floorY, minH, maxH);
  const gridData = createDensityGrid(points2D, cellSize);
  const walls = extractWallSegments(gridData, options);

  return {
    walls,
    points2DCount: points2D.length,
    gridData,
  };
}

/**
 * ④ 2D PIP/도면 캔버스 벡터 CAD 렌더링
 * @param {HTMLCanvasElement} canvas - HTML5 Canvas 객체
 * @param {Array<{x1, z1, x2, z2}>} walls - 벽선 좌표 배열
 * @param {Array<{position: [number, number, number], forward: [number, number, number]}>} cams - 카메라 포즈
 * @param {[number, number, number]|null} userPos - 현재 사용자 3D 위치
 * @param {number} userYaw - 현재 사용자 카메라 Yaw 회전각 (라디안)
 * @param {Object} options - { theme, panX, panY, zoom }
 */
export function renderFloorPlanCanvas(canvas, walls = [], cams = [], userPos = null, userYaw = 0, options = {}) {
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
  const gridLineColor = isDark ? 'rgba(255,255,255,0.06)' : 'rgba(0,0,0,0.05)';
  const wallOuterColor = isDark ? '#E6EAF0' : '#1A1A1A';
  const wallInnerColor = isDark ? '#6E86FF' : '#2563EB';
  const camColor = isDark ? 'rgba(110,134,255,0.4)' : 'rgba(37,99,235,0.3)';
  const userColor = isDark ? '#F59E0B' : '#D97706';

  ctx.clearRect(0, 0, width, height);
  ctx.fillStyle = bgColor;
  ctx.fillRect(0, 0, width, height);

  // 바운딩 박스 계산
  let minX = -3, maxX = 3;
  let minZ = -3, maxZ = 3;

  let hasBounds = false;
  if (walls && walls.length > 0) {
    minX = Infinity; maxX = -Infinity;
    minZ = Infinity; maxZ = -Infinity;
    for (let i = 0; i < walls.length; i++) {
      const w = walls[i];
      if (w.x1 < minX) minX = w.x1;
      if (w.x1 > maxX) maxX = w.x1;
      if (w.x2 < minX) minX = w.x2;
      if (w.x2 > maxX) maxX = w.x2;
      if (w.z1 < minZ) minZ = w.z1;
      if (w.z1 > maxZ) maxZ = w.z1;
      if (w.z2 < minZ) minZ = w.z2;
      if (w.z2 > maxZ) maxZ = w.z2;
    }
    hasBounds = true;
  }

  if (cams && cams.length > 0) {
    if (!hasBounds) {
      minX = Infinity; maxX = -Infinity;
      minZ = Infinity; maxZ = -Infinity;
    }
    for (let i = 0; i < cams.length; i++) {
      const p = cams[i].position;
      if (p) {
        if (p[0] < minX) minX = p[0];
        if (p[0] > maxX) maxX = p[0];
        if (p[2] < minZ) minZ = p[2];
        if (p[2] > maxZ) maxZ = p[2];
      }
    }
    hasBounds = true;
  }

  const rangeX = Math.max(2.0, maxX - minX);
  const rangeZ = Math.max(2.0, maxZ - minZ);
  const centerX = (minX + maxX) / 2;
  const centerZ = (minZ + maxZ) / 2;

  const panX = options.panX ?? 0;
  const panY = options.panY ?? 0;
  const zoom = options.zoom ?? 1.0;

  const size = Math.min(width, height) * 0.85 * zoom;
  const scale = size / Math.max(rangeX, rangeZ);

  const worldToCanvas = (x, z) => {
    const cx = width / 2 + (x - centerX) * scale + panX * dpr;
    const cy = height / 2 + (z - centerZ) * scale + panY * dpr;
    return [cx, cy];
  };

  // 1. CAD 그리드 배경선 (1m 간격)
  ctx.save();
  ctx.strokeStyle = gridLineColor;
  ctx.lineWidth = 1 * dpr;

  const gridStep = 1.0; // 1m
  const startGridX = Math.floor(minX - 2);
  const endGridX = Math.ceil(maxX + 2);
  const startGridZ = Math.floor(minZ - 2);
  const endGridZ = Math.ceil(maxZ + 2);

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
  ctx.stroke();
  ctx.restore();

  // 2. 2D CAD 벽선 (Wall Strokes) 렌더링
  if (walls && walls.length > 0) {
    ctx.save();
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';

    // 외곽 두꺼운 벽체 라인
    ctx.strokeStyle = wallOuterColor;
    ctx.lineWidth = Math.max(3 * dpr, 0.12 * scale);
    ctx.beginPath();
    for (let i = 0; i < walls.length; i++) {
      const w = walls[i];
      const [x1, y1] = worldToCanvas(w.x1, w.z1);
      const [x2, y2] = worldToCanvas(w.x2, w.z2);
      ctx.moveTo(x1, y1);
      ctx.lineTo(x2, y2);
    }
    ctx.stroke();

    // 중심 CAD 강조 라인
    ctx.strokeStyle = wallInnerColor;
    ctx.lineWidth = Math.max(1.5 * dpr, 0.04 * scale);
    ctx.beginPath();
    for (let i = 0; i < walls.length; i++) {
      const w = walls[i];
      const [x1, y1] = worldToCanvas(w.x1, w.z1);
      const [x2, y2] = worldToCanvas(w.x2, w.z2);
      ctx.moveTo(x1, y1);
      ctx.lineTo(x2, y2);
    }
    ctx.stroke();
    ctx.restore();
  }

  // 3. 촬영 동선 / 카메라 위치 (Waypoints) 매핑
  if (cams && cams.length > 0) {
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

  // 4. 현재 사용자 위치 및 시야각(FOV Cone) 매핑
  if (userPos) {
    ctx.save();
    const [ux, uy] = worldToCanvas(userPos[0], userPos[2]);

    // 시야각 부채꼴 (FOV Cone)
    const fov = (55 * Math.PI) / 180; // 55도 FOV
    const coneDist = 24 * dpr;
    const startAngle = userYaw - Math.PI / 2 - fov / 2;
    const endAngle = userYaw - Math.PI / 2 + fov / 2;

    ctx.fillStyle = isDark ? 'rgba(245, 158, 11, 0.25)' : 'rgba(217, 119, 6, 0.2)';
    ctx.beginPath();
    ctx.moveTo(ux, uy);
    ctx.arc(ux, uy, coneDist, startAngle, endAngle);
    ctx.closePath();
    ctx.fill();

    // 사용자 내 위치 아이콘
    ctx.fillStyle = userColor;
    ctx.strokeStyle = isDark ? '#101827' : '#FFFFFF';
    ctx.lineWidth = 2 * dpr;

    ctx.beginPath();
    ctx.arc(ux, uy, 6 * dpr, 0, Math.PI * 2);
    ctx.fill();
    ctx.stroke();

    ctx.restore();
  }
}
