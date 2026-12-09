// Pure geometry shared by the viewer and analysis worker. No DOM dependencies.

// ================ Plane fitting ================

/** Deterministic, bounded RANSAC for wall surfaces. Input must use scene Y-up. */
const positive = (n, fallback) => Number.isFinite(n) && n > 0 ? n : fallback;
const quantile = (sorted, p) => sorted[Math.min(sorted.length - 1, Math.floor((sorted.length - 1) * p))];

function planeFromThree(a, b, c) {
  const u = [b[0] - a[0], b[1] - a[1], b[2] - a[2]];
  const v = [c[0] - a[0], c[1] - a[1], c[2] - a[2]];
  const n = [u[1] * v[2] - u[2] * v[1], u[2] * v[0] - u[0] * v[2], u[0] * v[1] - u[1] * v[0]];
  const length = Math.hypot(...n);
  if (length < 1e-12) return null;
  for (let k = 0; k < 3; k++) n[k] /= length;
  return { n, d: -(n[0] * a[0] + n[1] * a[1] + n[2] * a[2]) };
}

const residual = (p, plane) => Math.abs(plane.n[0] * p[0] + plane.n[1] * p[1] + plane.n[2] * p[2] + plane.d);

/** Smallest eigenvector of a symmetric 3x3 covariance, using Jacobi rotations. */
export function fitPlane(points) {
  const mean = [0, 0, 0];
  for (const p of points) for (let i = 0; i < 3; i++) mean[i] += p[i] / points.length;
  const a = Array.from({ length: 3 }, () => [0, 0, 0]);
  const vectors = [[1, 0, 0], [0, 1, 0], [0, 0, 1]];
  for (const p of points) for (let i = 0; i < 3; i++) for (let j = 0; j < 3; j++) {
    a[i][j] += (p[i] - mean[i]) * (p[j] - mean[j]) / points.length;
  }
  for (let sweep = 0; sweep < 20; sweep++) {
    let row = 0, col = 1;
    for (const [i, j] of [[0, 2], [1, 2]]) if (Math.abs(a[i][j]) > Math.abs(a[row][col])) { row = i; col = j; }
    if (Math.abs(a[row][col]) < 1e-12) break;
    const angle = 0.5 * Math.atan2(2 * a[row][col], a[col][col] - a[row][row]);
    const c = Math.cos(angle), s = Math.sin(angle);
    const rr = a[row][row], cc = a[col][col], rc = a[row][col];
    for (let k = 0; k < 3; k++) if (k !== row && k !== col) {
      const kr = a[k][row], kc = a[k][col];
      a[k][row] = a[row][k] = c * kr - s * kc;
      a[k][col] = a[col][k] = s * kr + c * kc;
    }
    a[row][row] = c * c * rr - 2 * c * s * rc + s * s * cc;
    a[col][col] = s * s * rr + 2 * c * s * rc + c * c * cc;
    a[row][col] = a[col][row] = 0;
    for (let k = 0; k < 3; k++) {
      const vr = vectors[k][row], vc = vectors[k][col];
      vectors[k][row] = c * vr - s * vc; vectors[k][col] = s * vr + c * vc;
    }
  }
  const order = [0, 1, 2].sort((i, j) => a[i][i] - a[j][j]);
  const n = vectors.map((row) => row[order[0]]);
  if (n[2] < 0 || (Math.abs(n[2]) < 1e-9 && n[0] < 0)) for (let i = 0; i < 3; i++) n[i] *= -1;
  return { n, d: -n.reduce((sum, value, i) => sum + value * mean[i], 0),
    eigenvalues: order.map((i) => Math.max(0, a[i][i])) };
}

/**
 * Fit actual 3D planes before taking a 2D slice. Large tilt/weak height support is
 * diagnostic only. No Manhattan assumption, unobserved room closure, or Hough edges.
 */
export function fitVerticalWallPlanes(points, floorY = 0, options = {}) {
  const unit = positive(options.unitsPerMeter, 1);
  const cell = positive(options.planeVoxelSize, 0.05) * unit;
  const tolerance = positive(options.planeDistance, 0.035) * unit;
  const minLength = Math.max(positive(options.minLineLength, 0.4), 0.6) * unit;
  const minHeight = 0.45 * unit;
  const gap = Math.min(positive(options.maxLineGap, 0.18), 0.18) * unit;
  const sliceY = floorY + (Number.isFinite(options.sliceHeight) ? options.sliceHeight
    : ((options.minH ?? 0.8) + (options.maxH ?? 1.8)) / 2 * unit);
  const voxels = new Map(), sourcePoints = [];
  for (const p of points || []) {
    if (!Array.isArray(p) || p.length < 3 || !p.slice(0, 3).every(Number.isFinite)) continue;
    sourcePoints.push(p);
    const key = p.slice(0, 3).map((v) => Math.floor(v / cell + 1e-7)).join(',');
    if (!voxels.has(key)) voxels.set(key, p);
  }
  const ordered = [...voxels.values()].sort((a, b) => a[0] - b[0] || a[2] - b[2] || a[1] - b[1]);
  const stride = Math.max(1, Math.ceil(ordered.length / 6000));
  let remaining = ordered.filter((_, i) => i % stride === 0);
  let seed = 0x9e3779b9;
  const random = () => { seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0; return seed / 4294967296; };
  const walls = [], uncertain = [], surfaces = [];
  let planeCount = 0;
  let duplicatePlanes = 0;
  const minSupport = 18;
  for (let round = 0; round < 16 && remaining.length >= minSupport; round++) {
    let best = null, bestCount = minSupport - 1;
    for (let attempt = 0; attempt < Math.min(1024, options.planeIterations || 384); attempt++) {
      const triple = Array.from({ length: 3 }, () => remaining[Math.floor(random() * remaining.length)]);
      // Vertical pair hypotheses find weak walls even when floor/furniture points
      // dominate the sample; free 3D hypotheses still retain genuinely tilted walls.
      const dx = triple[1][0] - triple[0][0], dz = triple[1][2] - triple[0][2];
      const span = Math.hypot(dx, dz);
      const plane = attempt % 2 === 0 && span > minLength / 2
        ? { n: [dz / span, 0, -dx / span], d: (-dz * triple[0][0] + dx * triple[0][2]) / span }
        : planeFromThree(...triple);
      if (!plane || Math.abs(plane.n[1]) > 0.6) continue;
      let count = 0, sides = 0;
      for (const p of remaining) {
        const d = residual(p, plane);
        if (d <= tolerance) count++;
        else if (d >= tolerance * 2 && d <= tolerance * 4) sides++;
      }
      // A real surface must stand out from its neighboring volume, not merely fit random points.
      if (count > bestCount && count / Math.max(1, sides * 0.5) >= (options.planeContrast ?? 2.5)) { best = plane; bestCount = count; }
    }
    if (!best) break;
    for (let pass = 0; pass < 2; pass++) {
      const inliers = remaining.filter((p) => residual(p, best) <= tolerance);
      if (inliers.length < minSupport) break;
      best = fitPlane(inliers);
    }
    // Fit on bounded samples, but retain observed endpoints/support from the full input.
    const inliers = sourcePoints.filter((p) => residual(p, best) <= tolerance);
    if (inliers.length < minSupport) break;
    planeCount++;
    const center = [0, 0, 0];
    for (const p of inliers) for (let k = 0; k < 3; k++) center[k] += p[k] / inliers.length;
    const duplicate = surfaces.some((surface) => {
      const direction = Math.abs(surface.n.reduce((sum, value, k) => sum + value * best.n[k], 0));
      if (direction < Math.cos(18 * Math.PI / 180)) return false;
      let shared = 0;
      for (const p of inliers) if (surface.members.has(p)) shared++;
      // Reusing the same observations at slightly different angles is not another wall.
      const sharedFraction = shared / Math.min(inliers.length, surface.members.size);
      return sharedFraction >= 0.35
        || (direction >= Math.cos(10 * Math.PI / 180) && sharedFraction >= 0.15)
        || (direction >= Math.cos(12 * Math.PI / 180)
          && residual(center, surface) <= 0.12 * unit && residual(surface.center, best) <= 0.12 * unit);
    });
    if (duplicate) {
      duplicatePlanes++;
      remaining = remaining.filter((p) => residual(p, best) > tolerance * 2);
      continue;
    }
    const horizontalNormal = Math.hypot(best.n[0], best.n[2]);
    if (horizontalNormal < 1e-6 || Math.abs(best.n[1]) > 0.6) {
      remaining = remaining.filter((p) => residual(p, best) > tolerance);
      continue;
    }
    // Intersect the surface with the chosen horizontal drawing height.
    const nx = best.n[0] / horizontalNormal, nz = best.n[2] / horizontalNormal;
    const offset = -(best.d + best.n[1] * sliceY) / horizontalNormal;
    const ux = -nz, uz = nx;
    const projected = inliers.map((p) => ({ p, t: p[0] * ux + p[2] * uz })).sort((a, b) => a.t - b.t);
    const surfaceIndex = surfaces.length;
    surfaces.push({ ...best, center, support: inliers.length, members: new Set(inliers) });
    let start = 0;
    const ranges = [];
    const emit = (end) => {
      const rawGroup = projected.slice(start, end);
      if (rawGroup.length < minSupport) return;
      const origin = rawGroup[0].t;
      const bins = new Map();
      const binSize = 0.1 * unit;
      for (const { p, t } of rawGroup) {
        const index = Math.floor((t - origin) / binSize);
        let bin = bins.get(index);
        if (!bin) { bin = { min: Infinity, max: -Infinity, count: 0 }; bins.set(index, bin); }
        bin.min = Math.min(bin.min, p[1]); bin.max = Math.max(bin.max, p[1]); bin.count++;
      }
      const supportedBins = [...bins.entries()]
        .filter(([, bin]) => bin.count >= 3 && bin.max - bin.min >= minHeight * 0.5).map(([index]) => index);
      if (!supportedBins.length) return;
      const first = Math.min(...supportedBins), last = Math.max(...supportedBins);
      // Endpoints need local height support too; one-height floaters cannot lengthen a wall.
      const group = rawGroup.filter(({ t }) => {
        const index = Math.floor((t - origin) / binSize);
        return index >= first && index <= last;
      });
      const lo = group[0].t, hi = group.at(-1).t, length = hi - lo;
      if (length < minLength || group.length < minSupport) return;
      const ys = group.map(({ p }) => p[1]).sort((a, b) => a - b);
      const height = quantile(ys, 0.95) - quantile(ys, 0.05);
      if (height < minHeight) return;
      const keptBins = [...bins.entries()].filter(([index]) => index >= first && index <= last).map(([, bin]) => bin);
      const coverage = Math.min(1, keptBins.length / Math.max(1, Math.ceil(length / binSize)));
      const tallBins = keptBins.filter((bin) => bin.max - bin.min >= minHeight).length;
      const verticalCoverage = tallBins / keptBins.length;
      const rms = Math.sqrt(group.reduce((sum, { p }) => sum + residual(p, best) ** 2, 0) / group.length);
      const flatness = best.eigenvalues[0] / Math.max(best.eigenvalues[1], 1e-12);
      if (coverage < 0.6 || rms > tolerance * 0.75 || flatness > 0.15) return;
      // A sloped table/isolated vertical points cannot establish a wall by height span alone.
      const inferred = verticalCoverage < 0.45 || Math.abs(best.n[1]) > 0.35;
      const wall = { x1: nx * offset + ux * lo, z1: nz * offset + uz * lo,
        x2: nx * offset + ux * hi, z2: nz * offset + uz * hi,
        source: 'splat', observed: true, inferred,
        confidence: inferred ? 0.3 : Math.min(0.95, 0.6 + coverage * 0.15 + verticalCoverage * 0.15),
        heightSupport: 3, supportPoints: group.length, coverage, verticalCoverage,
        residual: rms, planeNormal: [...best.n], surfaceIndex, method: 'surface-plane-ransac' };
      (inferred ? uncertain : walls).push(wall);
      ranges.push([lo, hi]);
    };
    for (let i = 1; i <= projected.length; i++) {
      if (i === projected.length || projected[i].t - projected[i - 1].t > gap) { emit(i); start = i; }
    }
    // Suppress duplicates near this surface only in observed finite intervals.
    remaining = remaining.filter((p) => {
      if (residual(p, best) > tolerance * (ranges.length ? 2 : 1)) return true;
      if (!ranges.length) return false;
      const t = p[0] * ux + p[2] * uz;
      return !ranges.some(([lo, hi]) => t >= lo - cell && t <= hi + cell);
    });
  }
  const candidates = [...walls, ...uncertain];
  const familySupport = surfaces.map((surface) => surfaces.reduce((sum, other) => sum + (
    Math.abs(surface.n.reduce((dot, value, k) => dot + value * other.n[k], 0)) >= Math.cos(18 * Math.PI / 180)
      ? other.support : 0), 0));
  const maxFamilySupport = Math.max(1, ...familySupport);
  const maxSurfaceSupport = Math.max(1, ...surfaces.map((surface) => surface.support));
  const selected = candidates.filter((wall) => {
    if (familySupport[wall.surfaceIndex] < maxFamilySupport * 0.18) return false;
    const length = Math.hypot(wall.x2 - wall.x1, wall.z2 - wall.z1);
    if (wall.inferred) {
      // Keep a long, well-supported but tilted surface as dashed evidence; hide small weak fragments.
      return length >= 1.2 * unit && wall.verticalCoverage >= 0.2
        && wall.supportPoints >= maxSurfaceSupport * 0.1;
    }
    return length >= 1.5 * unit || wall.supportPoints >= maxSurfaceSupport * 0.1;
  });
  return { walls: selected, uncertain: candidates.filter((wall) => !selected.includes(wall)), diagnostics: { method: 'surface-plane-ransac',
    fittingPoints: Math.ceil(ordered.length / stride), planes: planeCount,
    duplicatePlanes, fittedWalls: selected.length, hiddenCandidates: candidates.length - selected.length } };
}

// ================ Floor orientation ================

// A broad, one-sided dominant surface is a floor hypothesis, not ground truth.
// Only used for standalone PLYs without camera/AR orientation metadata.
export function estimateFloorAlignment(input) {
  const valid = input.filter(p => p.slice(0, 3).every(Number.isFinite));
  const points = valid.filter((_, i) => i % Math.max(1, Math.ceil(valid.length / 2500)) === 0);
  if (points.length < 100) return null;
  const q = (axis, f) => points.map(p => p[axis]).sort((a,b) => a-b)[Math.floor((points.length-1)*f)];
  const extent = Math.max(...[0,1,2].map(k => q(k,.95)-q(k,.05)));
  const tolerance = extent * .007;
  if (!(tolerance > 1e-8)) return null;
  let seed = 73, best = null;
  const rand = () => ((seed = (Math.imul(seed,1664525)+1013904223) >>> 0) / 4294967296);
  for (let trial = 0; trial < 1000; trial++) {
    const [a,b,c] = [0,1,2].map(() => points[Math.floor(rand()*points.length)]);
    const u = b.map((v,k) => v-a[k]), v = c.map((v,k) => v-a[k]);
    let n = [u[1]*v[2]-u[2]*v[1],u[2]*v[0]-u[0]*v[2],u[0]*v[1]-u[1]*v[0]];
    const length = Math.hypot(...n);
    if (length < 1e-10) continue;
    n = n.map(v => v/length);
    const d = -n.reduce((s,v,k) => s+v*a[k],0);
    let hits=0, above=0, below=0;
    for (const p of points) {
      const r=n.reduce((s,v,k)=>s+v*p[k],d);
      if (Math.abs(r)<=tolerance) hits++;
      else if (r>0) above++; else below++;
    }
    if (hits < points.length*.12 || Math.min(above,below) > (above+below)*.12) continue;
    if (!best || hits>best.hits) best={n,d,hits};
  }
  if (!best) return null;
  for (let pass=0;pass<2;pass++) {
    const inliers=points.filter(p=>Math.abs(best.n.reduce((s,v,k)=>s+v*p[k],best.d))<=tolerance);
    best={...best,...fitPlane(inliers)};
  }
  if (best.eigenvalues[1] < extent*extent*.01) return null;
  const signed = points.map(p=>best.n.reduce((s,v,k)=>s+v*p[k],best.d)).sort((a,b)=>a-b);
  const sign=signed[Math.floor(signed.length*.5)]>=0?1:-1;
  return {up:best.n.map(v=>v*sign), floorY:-best.d*sign,
    support:best.hits/points.length, tolerance};
}

// ================ Local wall regions ================

// Local covariance planes + bounded region growing. Uses only observed points;
// disconnected runs remain separate, including door-sized openings.
export function extractLocalWallRegions(input, floorY, height, unit) {
  const cell=.18*unit, tolerance=.06*unit, bins=new Map();
  for (const p of input) {
    if (p[1]<floorY+.08*height || p[1]>floorY+.98*height) continue;
    const xyz=p.map(v=>Math.floor(v/cell)), key=xyz.join(',');
    if (!bins.has(key)) bins.set(key,{xyz,points:[]});
    bins.get(key).points.push(p);
  }
  const patches=new Map();
  const rejected={nonPlanar:0,horizontal:0,short:0,height:0,sparse:0};
  for (const [key,bin] of bins) {
    const neighbors=[];
    for(let x=-1;x<=1;x++)for(let y=-1;y<=1;y++)for(let z=-1;z<=1;z++) {
      const other=bins.get([bin.xyz[0]+x,bin.xyz[1]+y,bin.xyz[2]+z].join(','));
      if (other) neighbors.push(...other.points);
    }
    if (neighbors.length<12) continue;
    const center=[0,0,0];
    for(const p of bin.points)for(let k=0;k<3;k++)center[k]+=p[k]/bin.points.length;
    const nearby=neighbors.filter(p=>Math.hypot(...p.map((v,k)=>v-center[k]))<=.25*unit);
    if (nearby.length<12) continue;
    const sample=nearby.filter((_,i)=>i%Math.max(1,Math.ceil(nearby.length/96))===0);
    const plane=fitPlane(sample);
    if (plane.eigenvalues[1]<cell*cell*.015 || plane.eigenvalues[0]/plane.eigenvalues[1]>.16) {rejected.nonPlanar++;continue;}
    if (Math.abs(plane.n[1])>.35) {rejected.horizontal++;continue;}
    patches.set(key,{...bin,...plane,center});
  }
  const walls=[],visited=new Set();
  for (const [key,seed] of patches) {
    if (visited.has(key)) continue;
    const queue=[seed],region=[];
    visited.add(key);
    for(let index=0;index<queue.length;index++) {
      const current=queue[index];region.push(...current.points);
      for(let x=-1;x<=1;x++)for(let y=-1;y<=1;y++)for(let z=-1;z<=1;z++) {
        const nextKey=[current.xyz[0]+x,current.xyz[1]+y,current.xyz[2]+z].join(',');
        const next=patches.get(nextKey);
        if (!next || visited.has(nextKey)) continue;
        const direction=Math.abs(seed.n.reduce((s,n,k)=>s+n*next.n[k],0));
        const distance=Math.abs(seed.n.reduce((s,n,k)=>s+n*next.center[k],seed.d));
        if (direction<Math.cos(25*Math.PI/180) || distance>tolerance) continue;
        visited.add(nextKey);queue.push(next);
      }
    }
    if (region.length<30) continue;
    const plane=fitPlane(region.filter((_,i)=>i%Math.max(1,Math.ceil(region.length/3000))===0));
    if (Math.abs(plane.n[1])>.3) continue;
    const norm=Math.hypot(plane.n[0],plane.n[2]);
    const nx=plane.n[0]/norm,nz=plane.n[2]/norm,ux=-nz,uz=nx;
    const offset=-(plane.d+plane.n[1]*(floorY+.5*height))/norm;
    const projected=region.filter(p=>Math.abs(plane.n.reduce((s,n,k)=>s+n*p[k],plane.d))<=tolerance)
      .map(p=>({p,t:p[0]*ux+p[2]*uz})).sort((a,b)=>a.t-b.t);
    let start=0;
    const emit=end=>{
      const group=projected.slice(start,end);
      if (group.length<30) return;
      const lo=group[0].t,hi=group.at(-1).t,length=hi-lo;
      if (length<.7*unit) {rejected.short++;return;}
      const ys=group.map(v=>v.p[1]).sort((a,b)=>a-b);
      if (ys[Math.floor(ys.length*.95)]-ys[Math.floor(ys.length*.05)]<.5*unit) {rejected.height++;return;}
      const columns=new Map();
      for(const {p,t} of group) {
        const i=Math.floor((t-lo)/(.12*unit));
        if(!columns.has(i))columns.set(i,{lo:p[1],hi:p[1]});
        const b=columns.get(i);b.lo=Math.min(b.lo,p[1]);b.hi=Math.max(b.hi,p[1]);
      }
      const coverage=Math.min(1,columns.size/Math.ceil(length/(.12*unit)));
      const verticalCoverage=[...columns.values()].filter(b=>b.hi-b.lo>=.35*unit).length/columns.size;
      if(coverage<.7 || verticalCoverage<.5) {rejected.sparse++;return;}
      walls.push({x1:nx*offset+ux*lo,z1:nz*offset+uz*lo,x2:nx*offset+ux*hi,z2:nz*offset+uz*hi,
        source:'splat',inferred:true,observed:true,confidence:.45,coverage,verticalCoverage,
        supportPoints:group.length,planeNormal:plane.n,method:'local-plane-region'});
    };
    for(let i=1;i<=projected.length;i++)if(i===projected.length || projected[i].t-projected[i-1].t>.2*unit) {emit(i);start=i;}
  }
  return {walls,diagnostics:{cells:bins.size,verticalPatches:patches.size,regions:walls.length,rejected}};
}
