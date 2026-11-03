// PLY analysis pipeline. Pure computation; safe to import in a Worker.
import { fitPlane, fitVerticalWallPlanes, extractLocalWallRegions } from './wall_geometry.js';
export { fitVerticalWallPlanes } from './wall_geometry.js';

// ================ Point preprocessing and wall fusion ================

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

// ================ Spatial sampling and multi-height analysis ================

const quantile = (values, fraction) => {
  const sorted = [...values].sort((a,b)=>a-b);
  return sorted[Math.floor((sorted.length-1)*fraction)];
};

// Read all centers, retaining spatial representatives instead of file-order strides.
// Coarsen the grid when necessary so memory and fitting work stay bounded.
export function spatialSplatSample(count, readPoint, limit = 100000) {
  if (!count) return [];
  const coarse=[];
  for (let i=0;i<count;i+=Math.max(1,Math.ceil(count/4096))) {
    const p=readPoint(i);
    if (p.every(Number.isFinite)) coarse.push(p);
  }
  if (!coarse.length) return [];
  const lows=[0,1,2].map(k=>quantile(coarse.map(p=>p[k]),.01));
  const highs=[0,1,2].map(k=>quantile(coarse.map(p=>p[k]),.99));
  const extent=Math.max(...highs.map((v,k)=>v-lows[k]),1e-6);
  let cell=extent/240, cells=new Map();
  const insert=(map,p)=>{
    const xyz=p.map(v=>Math.floor(v/cell));
    const key=xyz.join(',');
    const distance=p.reduce((sum,v,k)=>sum+(v-(xyz[k]+.5)*cell)**2,0);
    const old=map.get(key);
    if (!old || distance<old.distance) map.set(key,{p,distance});
  };
  const coarsen=()=>{
    cell*=1.4;
    const next=new Map();
    for (const {p} of cells.values()) insert(next,p);
    cells=next;
  };
  for (let i=0;i<count;i++) {
    const p=readPoint(i);
    // Reject only gross floaters: a sparse wall may lie outside an axis percentile.
    if (!p.every(Number.isFinite) || p.some((v,k)=>v<lows[k]-extent || v>highs[k]+extent)) continue;
    insert(cells,p);
    if (cells.size>limit*2) coarsen();
  }
  while (cells.size>limit) coarsen();
  return [...cells.values()].map(v=>v.p).sort((a,b)=>a[0]-b[0]||a[2]-b[2]||a[1]-b[1]);
}

export function extractPlyFloorPlan(points, floorY) {
  const heights=points.map(p=>p[1]-floorY).filter(h=>Number.isFinite(h)&&h>0);
  if (heights.length<30) return {walls:[],unitsPerMeter:1,diagnostics:{method:'ply-multi-height',reason:'insufficient-points'}};
  const height=Math.max(quantile(heights,.98),1e-6);
  // A relative processing scale, not a measurement in meters.
  const unit=height/2.4;
  const bands=[[.12,.9],[.08,.6],[.38,.98]];
  const results=bands.map(([lo,hi])=>extractFloorPlan(points,floorY,{
    unitsPerMeter:unit,minH:lo*height/unit,maxH:hi*height/unit,
    sliceHeight:.5*height,cellSize:.03,minLineLength:.4,maxLineGap:.18,
    planeContrast:1.8,planeIterations:768,
  }));
  const matches=(a,b)=>{
    const ax=a.x2-a.x1,az=a.z2-a.z1,bx=b.x2-b.x1,bz=b.z2-b.z1;
    const al=Math.hypot(ax,az),bl=Math.hypot(bx,bz);
    if (!al || !bl || Math.abs((ax*bx+az*bz)/al/bl)<Math.cos(8*Math.PI/180)) return false;
    const distance=Math.abs((b.x1+b.x2-a.x1-a.x2)/2*az-(b.z1+b.z2-a.z1-a.z2)/2*ax)/al;
    if (distance>.12*unit) return false;
    const t1=((b.x1-a.x1)*ax+(b.z1-a.z1)*az)/al;
    const t2=((b.x2-a.x1)*ax+(b.z2-a.z1)*az)/al;
    return Math.min(al,Math.max(t1,t2))-Math.max(0,Math.min(t1,t2))>=.5*Math.min(al,bl);
  };
  const main=results[0].walls.filter(w=>results.slice(1).some(r=>r.walls.some(other=>matches(w,other))));
  const extra=results[1].walls.filter(w=>results[2].walls.some(other=>matches(w,other)))
    .filter(w=>!main.some(other=>matches(w,other)) && Math.hypot(w.x2-w.x1,w.z2-w.z1)>=unit && w.verticalCoverage>=.45)
    .map(w=>({...w,inferred:true,confidence:Math.min(w.confidence,.45)}));
  const local=extractLocalWallRegions(points,floorY,height,unit);
  const single=results.flatMap(r=>r.walls).filter(w=>
    Math.hypot(w.x2-w.x1,w.z2-w.z1)>=1.8*unit && w.verticalCoverage>=.8 && w.coverage>=.85
    && Math.abs(w.planeNormal[1])<=.15);
  const weak=[];
  for(const candidate of [...extra,...local.walls,...single]) {
    if(main.some(w=>matches(w,candidate)) || weak.some(w=>matches(w,candidate))) continue;
    weak.push({...candidate,inferred:true,confidence:Math.min(candidate.confidence,.45)});
  }
  const walls=fuseFloorPlanWalls([...main,...weak],[],unit);
  const candidates=[...results.flatMap(r=>r.candidateWalls),...local.walls];
  const debugWalls=candidates.map(w=>{
    const accepted=walls.some(other=>matches(w,other));
    const reason=accepted ? 'displayed' :
      Math.hypot(w.x2-w.x1,w.z2-w.z1)<1.4*unit ? 'short-or-local-only' : 'insufficient-height-or-repeat';
    return {...w,accepted,reason};
  });
  return {walls,unitsPerMeter:unit,points2DCount:results[0].points2DCount,
    debugWalls,
    diagnostics:{method:'ply-local-regions-v2',relativeHeight:height,relativeScale:unit,
      sampledPoints:points.length,displayedWalls:walls.length,solidWalls:walls.filter(w=>!w.inferred).length,
      tentativeWalls:walls.filter(w=>w.inferred).length,candidateCount:candidates.length,
      rejectedCandidates:debugWalls.filter(w=>!w.accepted).length,local:local.diagnostics,
      bands:results.map((r,i)=>({range:bands[i],...r.diagnostics}))}};
}

// ================ Analysis-only splat preservation ================

const identity=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1];
const types={char:[1,'getInt8'],uchar:[1,'getUint8'],int8:[1,'getInt8'],uint8:[1,'getUint8'],
  short:[2,'getInt16'],ushort:[2,'getUint16'],int16:[2,'getInt16'],uint16:[2,'getUint16'],
  int:[4,'getInt32'],uint:[4,'getUint32'],int32:[4,'getInt32'],uint32:[4,'getUint32'],
  float:[4,'getFloat32'],float32:[4,'getFloat32'],double:[8,'getFloat64'],float64:[8,'getFloat64']};

export function readAnalysisPly(buffer, matrix=identity, normalMatrix=[1,0,0,0,1,0,0,0,1]) {
  const bytes=new Uint8Array(buffer);
  const header=new TextDecoder().decode(bytes.subarray(0,Math.min(bytes.length,1024*1024)));
  const match=/end_header\r?\n/.exec(header);
  if (!match) throw new Error('PLY 헤더를 읽을 수 없습니다');
  const text=header.slice(0,match.index+match[0].length);
  const offset=new TextEncoder().encode(text).length;
  if (!/^ply\r?\n/.test(text) || !/format binary_little_endian 1\.0/.test(text)) {
    throw new Error('분석용 보존은 binary_little_endian PLY를 지원합니다');
  }
  let element=null,count=0,stride=0;
  const properties=new Map();
  for (const line of text.split(/\r?\n/)) {
    const parts=line.trim().split(/\s+/);
    if (parts[0]==='element') {
      if (element===null && parts[1]!=='vertex' && Number(parts[2])>0) throw new Error('지원하지 않는 PLY 요소 순서');
      element=parts[1];if(element==='vertex')count=Number(parts[2]);
    } else if(parts[0]==='property' && element==='vertex') {
      const type=types[parts[1]];
      if (!type) throw new Error('지원하지 않는 PLY 속성 형식');
      properties.set(parts[2],{offset:stride,type});stride+=type[0];
    }
  }
  if (!Number.isSafeInteger(count) || count<0 || !stride || offset+count*stride>bytes.length
    || !['x','y','z','opacity'].every(k=>properties.has(k))) throw new Error('PLY 정점 데이터가 유효하지 않습니다');
  const view=new DataView(buffer);
  const read=(i,key)=>{
    const p=properties.get(key);return p ? view[p.type[1]](offset+i*stride+p.offset,true) : NaN;
  };
  const point=i=>{
    const x=read(i,'x'),y=read(i,'y'),z=read(i,'z');
    return [matrix[0]*x+matrix[4]*y+matrix[8]*z+matrix[12],
      matrix[1]*x+matrix[5]*y+matrix[9]*z+matrix[13],matrix[2]*x+matrix[6]*y+matrix[10]*z+matrix[14]];
  };
  const shape=i=>{
    const scales=[0,1,2].map(k=>Math.exp(read(i,`scale_${k}`)));
    const q=[1,2,3,0].map(k=>read(i,`rot_${k}`)); // PLY wxyz -> xyzw
    if(![...scales,...q].every(Number.isFinite) || Math.hypot(...q)<1e-6) return null;
    const order=[0,1,2].sort((a,b)=>scales[a]-scales[b]);
    const axis=[0,0,0];axis[order[0]]=1;
    const norm=Math.hypot(...q),[x,y,z,w]=q.map(v=>v/norm),[a,b,c]=axis;
    const tx=2*(y*c-z*b),ty=2*(z*a-x*c),tz=2*(x*b-y*a);
    const n=[a+w*tx+y*tz-z*ty,b+w*ty+z*tx-x*tz,c+w*tz+x*ty-y*tx];
    const transformed=[0,1,2].map(k=>normalMatrix[k]*n[0]+normalMatrix[k+3]*n[1]+normalMatrix[k+6]*n[2]);
    const length=Math.hypot(...transformed);
    return {normal:transformed.map(v=>v/length),flatness:scales[order[0]]/scales[order[1]],
      elongation:scales[order[2]]/scales[order[1]]};
  };
  return {count,point,shape,alpha:i=>Math.floor(255/(1+Math.exp(-read(i,'opacity'))))};
}

export function preserveAnalysisSplats(ply, base, floorY, unit) {
  const cell=.025*unit, representatives=new Map();
  const bounds=[0,1,2].map(k=>{
    const a=base.map(p=>p[k]).sort((a,b)=>a-b);
    return [a[Math.floor(a.length*.01)],a[Math.floor(a.length*.99)]];
  });
  const extent=Math.max(...bounds.map(b=>b[1]-b[0]),unit);
  const stats={vertices:ply.count,belowAnalysisThreshold:0,lowOpacity:0,retained:0,rejected:0,
    planarSupportRejected:0,shapeRejected:0};
  let gridCell=cell;
  const add=(map,record)=>{
    const key=record.p.map(v=>Math.floor(v/gridCell)).join(',');
    const old=map.get(key);
    if (!old || record.alpha>old.alpha)map.set(key,record);
  };
  for(let i=0;i<ply.count;i++) {
    const alpha=ply.alpha(i);
    if(!Number.isFinite(alpha) || alpha<5){stats.belowAnalysisThreshold++;continue;}
    if(alpha<20)stats.lowOpacity++;
    const p=ply.point(i);
    if(!p.every(Number.isFinite) || p.some((v,k)=>v<bounds[k][0]-extent || v>bounds[k][1]+extent))continue;
    add(representatives,{p,alpha,index:i});
    if(representatives.size>160000) {
      gridCell*=1.4;
      const next=new Map();for(const r of representatives.values())add(next,r);
      representatives.clear();for(const [k,v] of next)representatives.set(k,v);
    }
  }
  const records=[...representatives.values()], support=new Map(), radius=.2*unit;
  for(const p of [...base,...records.map(r=>r.p)]) {
    const key=p.map(v=>Math.floor(v/radius)).join(',');
    if(!support.has(key))support.set(key,[]);
    // Spatial representatives bound the local covariance workload.
    const bin=support.get(key);if(bin.length<96)bin.push(p);
  }
  const retained=[],debugPoints=[];
  const lowRecords=records.filter(r=>r.alpha<20).sort((a,b)=>a.p[0]-b.p[0]||a.p[2]-b.p[2]||a.p[1]-b.p[1]);
  const evaluationStride=Math.max(1,Math.ceil(lowRecords.length/18000));
  stats.evaluated=0;
  stats.notEvaluated=lowRecords.length-Math.ceil(lowRecords.length/evaluationStride);
  for(let index=0;index<lowRecords.length;index+=evaluationStride) {
    const record=lowRecords[index];
    stats.evaluated++;
    const {p}=record,xyz=p.map(v=>Math.floor(v/radius)),neighbors=[];
    for(let x=-1;x<=1;x++)for(let y=-1;y<=1;y++)for(let z=-1;z<=1;z++) {
      const bin=support.get([xyz[0]+x,xyz[1]+y,xyz[2]+z].join(','));
      if(bin)for(const q of bin)if(Math.hypot(...q.map((v,k)=>v-p[k]))<=radius)neighbors.push(q);
    }
    let keep=false,reason='planar-support';
    const shape=ply.shape(record.index);
    if(neighbors.length>=12) {
      const sample=neighbors.filter((_,i)=>i%Math.max(1,Math.ceil(neighbors.length/96))===0);
      const plane=fitPlane(sample);
      const distance=Math.abs(plane.n.reduce((s,n,k)=>s+n*p[k],plane.d));
      if(plane.eigenvalues[1]>radius*radius*.02 && plane.eigenvalues[0]/plane.eigenvalues[1]<.1
        && Math.abs(plane.n[1])<.35 && distance<.04*unit && p[1]>floorY+.12*unit) {
        // Gaussian axes are supporting evidence, not measured surface normals.
        const flat=shape && shape.flatness<.35;
        const agreement=flat ? Math.abs(shape.normal.reduce((s,n,k)=>s+n*plane.n[k],0)) : 1;
        const score=.55+Math.min(.2,record.alpha/20*.2)+(flat && agreement>.8 ? .2 : 0);
        keep=score>=.6 && (!flat || agreement>.65) && (!shape || shape.elongation<15);
        if(!keep)reason='shape';
      }
      // A thin Gaussian can propose a direction when a mixed neighborhood has
      // no single PCA plane. Require a dense finite slab, not the axis alone.
      if(!keep && reason==='planar-support' && shape && shape.flatness<.25 && shape.elongation<12
        && Math.abs(shape.normal[1])<.25 && p[1]>floorY+.12*unit) {
        const distances=sample.map(q=>({p:q,d:Math.abs(shape.normal.reduce((s,n,k)=>s+n*(q[k]-p[k]),0))}));
        const slab=distances.filter(q=>q.d<.025*unit).map(q=>q.p);
        const sides=distances.filter(q=>q.d>=.05*unit && q.d<=.1*unit).length;
        const tangent=[-shape.normal[2],0,shape.normal[0]];
        const horizontal=slab.map(q=>q[0]*tangent[0]+q[2]*tangent[2]);
        const ys=slab.map(q=>q[1]);
        keep=slab.length>=16 && slab.length/Math.max(1,sides*.5)>=2.5
          && Math.max(...ys)-Math.min(...ys)>=.15*unit
          && Math.max(...horizontal)-Math.min(...horizontal)>=.12*unit;
      }
    }
    if(keep){retained.push(p);stats.retained++;}else {stats.rejected++;stats[reason==='shape'?'shapeRejected':'planarSupportRejected']++;}
    debugPoints.push({position:p,retained:keep,reason:keep?'retained':reason});
  }
  const points=spatialSplatSample(retained.length,i=>retained[i],30000);
  const debugStride=Math.max(1,Math.ceil(debugPoints.length/3000));
  return {points,stats:{...stats,representatives:records.length,retainedSample:points.length},
    debugPoints:debugPoints.filter((_,i)=>i%debugStride===0)};
}

export function analyzeWithPreservedSplats(buffer, base, floorY, matrix, normalMatrix) {
  const baseline=extractPlyFloorPlan(base,floorY);
  if(base.length<30)return baseline;
  const ply=readAnalysisPly(buffer,matrix,normalMatrix);
  const preservation=preserveAnalysisSplats(ply,base,floorY,baseline.unitsPerMeter);
  if(!preservation.points.length)return {...baseline,preservedPoints:preservation.debugPoints,
    diagnostics:{...baseline.diagnostics,preservation:preservation.stats}};
  const all=[...base,...preservation.points];
  const sampled=spatialSplatSample(all.length,i=>all[i],110000);
  const augmented=extractPlyFloorPlan(sampled,floorY);
  const unit=baseline.unitsPerMeter;
  const matches=(a,b)=>{
    const dx=a.x2-a.x1,dz=a.z2-a.z1,length=Math.hypot(dx,dz);
    const bx=b.x2-b.x1,bz=b.z2-b.z1,bl=Math.hypot(bx,bz);
    if(!length || !bl || Math.abs((dx*bx+dz*bz)/length/bl)<Math.cos(Math.PI/18))return false;
    const distance=Math.abs(((b.x1+b.x2-a.x1-a.x2)*dz-(b.z1+b.z2-a.z1-a.z2)*dx)/2/length);
    const ts=[b.x1,b.x2].map((x,i)=>((x-a.x1)*dx+([b.z1,b.z2][i]-a.z1)*dz)/length);
    return distance<.15*unit && Math.min(length,Math.max(...ts))-Math.max(0,Math.min(...ts))>0;
  };
  const extra=augmented.walls.filter(w=>!baseline.walls.some(b=>matches(b,w))).filter(w=>{
    const dx=w.x2-w.x1,dz=w.z2-w.z1,len=Math.hypot(dx,dz);
    return len>unit && preservation.points.filter(p=>{
      const t=((p[0]-w.x1)*dx+(p[2]-w.z1)*dz)/len;
      return t>=0 && t<=len && Math.abs((p[0]-w.x1)*dz-(p[2]-w.z1)*dx)/len<.05*unit;
    }).length>=30;
  }).map(w=>({...w,inferred:true,confidence:Math.min(w.confidence,.4),method:'preserved-splats'}));
  const walls=[...baseline.walls,...extra];
  return {...baseline,walls,preservedPoints:preservation.debugPoints,
    debugWalls:[...(baseline.debugWalls || []),...extra.map(w=>({...w,accepted:true,reason:'preserved-splats'}))],
    diagnostics:{...baseline.diagnostics,method:'ply-preserved-splats-v3',displayedWalls:walls.length,
      candidateCount:(baseline.diagnostics.candidateCount || 0)+extra.length,
      tentativeWalls:walls.filter(w=>w.inferred).length,preservation:{...preservation.stats,addedWalls:extra.length}}};
}
