// Canvas display, top-view capture and presentation transforms.
const positive = (value, fallback) => Number.isFinite(value) && value > 0 ? value : fallback;

// ================ Map projection and visual cleanup ================

// Presentation transforms only: observed geometry remains unchanged.
export function chooseMapRotation(walls = []) {
  const wall = walls.filter(w => !w.inferred).sort((a,b) =>
    Math.hypot(b.x2-b.x1,b.z2-b.z1)-Math.hypot(a.x2-a.x1,a.z2-a.z1))[0];
  if (!wall) return 0;
  let angle = Math.atan2(wall.z2-wall.z1,wall.x2-wall.x1);
  while (angle > Math.PI/2) angle -= Math.PI;
  while (angle <= -Math.PI/2) angle += Math.PI;
  return -angle;
}

export function mapProjection(walls, cams, snapshot, width, height, dpr, options) {
  const angle = options.mapRotation || 0, c = Math.cos(angle), s = Math.sin(angle);
  const rotate = (x,z) => [c*x-s*z,s*x+c*z];
  const points = [];
  for (const w of walls) points.push([w.x1,w.z1],[w.x2,w.z2]);
  for (const cam of cams) if (cam.position) points.push([cam.position[0],cam.position[2]]);
  const b = snapshot?.contentBounds || snapshot?.bounds;
  if (b) points.push([b.minX,b.minZ],[b.minX,b.maxZ],[b.maxX,b.minZ],[b.maxX,b.maxZ]);
  if (!points.length) points.push([-3,-3],[3,3]);
  const rotated = points.map(p => rotate(...p));
  const xs = rotated.map(p=>p[0]), zs = rotated.map(p=>p[1]);
  const minX=Math.min(...xs),maxX=Math.max(...xs),minZ=Math.min(...zs),maxZ=Math.max(...zs);
  const unit = options.unitsPerMeter > 0 ? options.unitsPerMeter : 1;
  const scale = Math.min(width,height)*.85*(options.zoom ?? 1)/Math.max(2*unit,maxX-minX,maxZ-minZ);
  const origin = [width/2-(minX+maxX)/2*scale+(options.panX || 0)*dpr,
    height/2-(minZ+maxZ)/2*scale+(options.panY || 0)*dpr];
  return {angle,scale,origin,worldToCanvas:(x,z)=>{
    const p=rotate(x,z);return [origin[0]+p[0]*scale,origin[1]+p[1]*scale];
  }};
}

export function trimWallOvershoots(walls, unit = 1) {
  const cross = (a,b) => a[0]*b[1]-a[1]*b[0];
  return walls.map((wall,index) => {
    if (wall.source && wall.source !== 'splat') return {...wall};
    const a=[wall.x1,wall.z1], u=[wall.x2-wall.x1,wall.z2-wall.z1];
    const length=Math.hypot(...u), limit=Math.min(.3*unit,length*.2);
    let start=0,end=1;
    for (let j=0;j<walls.length;j++) {
      if (j===index || walls[j].inferred) continue;
      const other=walls[j], b=[other.x1,other.z1],v=[other.x2-other.x1,other.z2-other.z1];
      const denominator=cross(u,v);
      if (Math.abs(denominator)<length*Math.hypot(...v)*.5) continue;
      const delta=[b[0]-a[0],b[1]-a[1]];
      const t=cross(delta,v)/denominator, s=cross(delta,u)/denominator;
      if (t<0 || t>1 || s<0 || s>1) continue; // Never bridge an unobserved gap.
      if (t*length>1e-6 && t*length<=limit && (!start || t<start)) start=t;
      if ((1-t)*length>1e-6 && (1-t)*length<=limit && (end===1 || t>end)) end=t;
    }
    return {...wall,x1:a[0]+u[0]*start,z1:a[1]+u[1]*start,x2:a[0]+u[0]*end,z2:a[1]+u[1]*end};
  });
}

// Only mask the outside of supported finite boundary segments, never fill gaps
// or use an interior partition as a room boundary.
export function imageBoundarySegments(walls, unit = 1) {
  const solid=walls.filter(w=>!w.inferred && Math.hypot(w.x2-w.x1,w.z2-w.z1)>=unit);
  if (solid.length<3) return [];
  const points=solid.flatMap(w=>[[w.x1,w.z1],[w.x2,w.z2]]);
  const center=points.reduce((s,p)=>[s[0]+p[0]/points.length,s[1]+p[1]/points.length],[0,0]);
  const segments=solid.map(w=>{
    const length=Math.hypot(w.x2-w.x1,w.z2-w.z1), ux=(w.x2-w.x1)/length,uz=(w.z2-w.z1)/length;
    const side=(x,z)=>(x-w.x1)*(-uz)+(z-w.z1)*ux;
    const sign=side(...center)>=0?1:-1;
    if (Math.abs(side(...center))<.25*unit || points.some(p=>side(...p)*sign<-.08*unit)) return null;
    return {x:w.x1,z:w.z1,ux,uz,length,sign};
  }).filter(Boolean);
  if (!segments.some(a=>segments.some(b=>Math.abs(a.ux*b.uz-a.uz*b.ux)>.5))) return [];
  return segments;
}

// Preserve color detail; fade only the image rim and observed wall exteriors.
export function softenMapPixels(data, width, height, bounds, walls = [], unit = 1) {
  const fade = Math.max(1,Math.min(width,height)*.025);
  const segments=bounds ? imageBoundarySegments(walls,unit) : [];
  for (let y=0;y<height;y++) for (let x=0;x<width;x++) {
    const i=(y*width+x)*4;
    const t=Math.min(1,Math.min(x,y,width-1-x,height-1-y)/fade);
    let alpha=t*t*(3-2*t);
    if (segments.length) {
      const px=bounds.minX+(x+.5)/width*(bounds.maxX-bounds.minX);
      const pz=bounds.minZ+(y+.5)/height*(bounds.maxZ-bounds.minZ);
      for (const segment of segments) {
        const dx=px-segment.x,dz=pz-segment.z;
        const along=dx*segment.ux+dz*segment.uz;
        if (along<0 || along>segment.length) continue;
        const outside=-(dx*(-segment.uz)+dz*segment.ux)*segment.sign;
        if (outside>0) alpha*=Math.max(0,1-outside/(.12*unit));
      }
    }
    data[i+3]=Math.round(data[i+3]*alpha);
  }
}

export function makeSoftMapImage(image, bounds, walls, unit) {
  const canvas=document.createElement('canvas');
  canvas.width=image.width;canvas.height=image.height;
  const context=canvas.getContext('2d');
  context.drawImage(image,0,0);
  const pixels=context.getImageData(0,0,canvas.width,canvas.height);
  softenMapPixels(pixels.data,canvas.width,canvas.height,bounds,walls,unit);
  context.putImageData(pixels,0,0);
  return canvas;
}

// ================ Top-view snapshot ================

// One-off orthographic rendering. The live camera, sort order and material are untouched.
export function selectTopViewSplats(points, floorY, unitsPerMeter = 1) {
  const unit = unitsPerMeter > 0 ? unitsPerMeter : 1;
  return points.filter(p => p.every(Number.isFinite) &&
    p[1] >= floorY - 0.15 * unit && p[1] <= floorY + 1.8 * unit)
    .sort((a, b) => a[1] - b[1]); // Far to near for a downward camera.
}

export function captureTopViewSnapshot(THREE, viewer, floorY, unit, walls = []) {
  const source = viewer.splatMesh;
  const renderer = viewer.renderer;
  if (!source || !renderer) throw new Error('뷰어가 아직 준비되지 않았습니다');
  const point = new THREE.Vector3();
  source.updateWorldMatrix(true, false);
  const points = [];
  for (let i = 0; i < source.getSplatCount(); i++) {
    source.getSplatCenter(i, point, true);
    point.applyMatrix4(source.matrixWorld);
    points.push([point.x, point.y, point.z, i]);
  }
  const selected = selectTopViewSplats(points, floorY, unit);
  if (!selected.length) throw new Error('탑뷰에 표시할 점이 없습니다');
  const percentile = (axis, q) => {
    const values = selected.map(p => p[axis]).sort((a, b) => a - b);
    return values[Math.floor((values.length - 1) * q)];
  };
  let minX = percentile(0, .02), maxX = percentile(0, .98);
  let minZ = percentile(2, .02), maxZ = percentile(2, .98);
  for (const w of walls) {
    minX = Math.min(minX, w.x1, w.x2); maxX = Math.max(maxX, w.x1, w.x2);
    minZ = Math.min(minZ, w.z1, w.z2); maxZ = Math.max(maxZ, w.z1, w.z2);
  }
  const span = Math.max(maxX - minX, maxZ - minZ, unit) * 1.1;
  const cx = (minX + maxX) / 2, cz = (minZ + maxZ) / 2;
  const bounds = { minX: cx - span / 2, maxX: cx + span / 2,
    minZ: cz - span / 2, maxZ: cz + span / 2 };
  const size = 1024;
  const camera = new THREE.OrthographicCamera(-size / 2, size / 2, size / 2, -size / 2, .01 * unit, 8 * unit);
  camera.zoom = size / span;
  camera.position.set(cx, floorY + 4 * unit, cz);
  camera.up.set(0, 0, -1);
  camera.lookAt(cx, floorY, cz);
  camera.updateProjectionMatrix();
  const geometry = source.geometry.clone();
  geometry.attributes.splatIndex.set(selected.map(p => p[3]));
  geometry.attributes.splatIndex.needsUpdate = true;
  geometry.instanceCount = selected.length;
  geometry.setDrawRange(0, selected.length);
  // Clone uniform values, but share immutable GPU textures with the source.
  const material = source.material.clone();
  for (const [name, uniform] of Object.entries(source.material.uniforms)) {
    if (uniform.value?.isTexture) material.uniforms[name].value = uniform.value;
  }
  const u = material.uniforms;
  u.viewport.value.set(size, size);
  u.basisViewport.value.set(1 / size, 1 / size);
  u.orthographicMode.value = 1;
  u.orthoZoom.value = camera.zoom;
  u.inverseFocalAdjustment.value = 1;
  if (u.sphericalHarmonicsDegree) u.sphericalHarmonicsDegree.value = 0;
  if (u.fadeInComplete) u.fadeInComplete.value = 1;
  const mesh = new THREE.Mesh(geometry, material);
  source.updateWorldMatrix(true, false);
  mesh.matrixAutoUpdate = false;
  mesh.matrix.copy(source.matrixWorld);
  mesh.frustumCulled = false;
  const scene = new THREE.Scene();
  scene.add(mesh);
  const target = new THREE.WebGLRenderTarget(size, size);
  target.texture.colorSpace = THREE.SRGBColorSpace;
  const previousTarget = renderer.getRenderTarget();
  const previousColor = renderer.getClearColor(new THREE.Color());
  const previousAlpha = renderer.getClearAlpha();
  const viewport = renderer.getViewport(new THREE.Vector4());
  const scissor = renderer.getScissor(new THREE.Vector4());
  const scissorTest = renderer.getScissorTest();
  try {
    renderer.setRenderTarget(target);
    renderer.setScissorTest(false);
    renderer.setClearColor(0x000000, 0);
    renderer.clear();
    renderer.render(scene, camera);
    const pixels = new Uint8Array(size * size * 4);
    renderer.readRenderTargetPixels(target, 0, 0, size, size, pixels);
    let visiblePixels = 0;
    for (let i = 0; i < pixels.length; i += 4) {
      const alpha = pixels[i + 3];
      if (!alpha) continue;
      visiblePixels++;
      // WebGL blending stores premultiplied RGB; ImageData expects straight RGB.
      for (let c = 0; c < 3; c++) pixels[i + c] = Math.min(255, Math.round(pixels[i + c] * 255 / alpha));
    }
    if (!visiblePixels) throw new Error('탑뷰 렌더링 결과가 비어 있습니다');
    const canvas = document.createElement('canvas');
    canvas.width = canvas.height = size;
    const context = canvas.getContext('2d');
    const image = context.createImageData(size, size);
    for (let y = 0; y < size; y++) {
      image.data.set(pixels.subarray((size - 1 - y) * size * 4, (size - y) * size * 4), y * size * 4);
    }
    context.putImageData(image, 0, 0);
    return { image: canvas, bounds, contentBounds: {minX,maxX,minZ,maxZ} };
  } finally {
    renderer.setRenderTarget(previousTarget);
    renderer.setViewport(viewport);
    renderer.setScissor(scissor);
    renderer.setScissorTest(scissorTest);
    renderer.setClearColor(previousColor, previousAlpha);
    geometry.dispose(); material.dispose(); target.dispose();
  }
}

// ================ Canvas rendering ================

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
  const { angle, scale, origin, worldToCanvas } = mapProjection([...walls,...(options.debugWalls || [])], cams, snapshot, width, height, dpr, options);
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

  for (const point of options.debugPoints || []) {
    const [x,y]=worldToCanvas(point.position[0],point.position[2]);
    ctx.save();
    ctx.fillStyle=point.retained ? '#0891B2' : '#E11D48';
    ctx.globalAlpha=point.retained ? .8 : .35;
    ctx.fillRect(x-dpr,y-dpr,2*dpr,2*dpr);
    ctx.restore();
  }
  // Diagnostic candidates are separate from the final geometry and image mask.
  for (const candidate of options.debugWalls || []) {
    ctx.save();
    ctx.globalAlpha = .7;
    ctx.strokeStyle = candidate.accepted ? '#9333EA' :
      (candidate.reason === 'short-or-local-only' ? '#DC2626' : '#EA580C');
    ctx.lineWidth = 1.5*dpr;
    ctx.setLineDash([3*dpr,3*dpr]);
    ctx.beginPath();
    ctx.moveTo(...worldToCanvas(candidate.x1,candidate.z1));
    ctx.lineTo(...worldToCanvas(candidate.x2,candidate.z2));
    ctx.stroke();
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
