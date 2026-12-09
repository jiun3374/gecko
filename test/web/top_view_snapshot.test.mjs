import test from 'node:test';
import assert from 'node:assert/strict';
import * as THREE from '../../assets/web/lib/three.module.min.js';
import { selectTopViewSplats, captureTopViewSnapshot } from '../../assets/web/lib/floor_plan_view.js';
import { renderFloorPlanCanvas } from '../../assets/web/lib/floor_plan_view.js';

test('top view removes ceiling/outliers, preserves floor and sorts far-to-near at any scale', () => {
  for (const unit of [.25, 1, 3]) {
    const points = [[0, 1.7, 0, 0], [0, 2.3, 0, 1], [0, 0, 0, 2], [0, -.3, 0, 3]].map(p => [p[0], p[1] * unit + 5, p[2], p[3]]);
    points.push([NaN, 5, 0, 4]);
    assert.deepEqual(selectTopViewSplats(points, 5, unit).map(p => p[3]), [2, 0]);
    assert.equal(points.length, 5);
  }
});

test('snapshot uses independent camera/material/order and restores renderer on GPU failure', () => {
  const source = new THREE.Mesh(new THREE.InstancedBufferGeometry(), new THREE.ShaderMaterial({uniforms: {
    viewport: {value: new THREE.Vector2()}, basisViewport: {value: new THREE.Vector2()},
    orthographicMode: {value: 0}, orthoZoom: {value: 1}, inverseFocalAdjustment: {value: 1},
  }}));
  source.geometry.setAttribute('splatIndex', new THREE.InstancedBufferAttribute(new Uint32Array([0,1,2]), 1));
  source.getSplatCount = () => 3;
  const points = [[0,1.5,0], [1,0,1], [0,3,0]];
  source.getSplatCenter = (i, out) => out.fromArray(points[i]);
  const previous = {};
  let current = previous, scissorTest = true, alpha = .5;
  const renderer = {
    getRenderTarget: () => current, setRenderTarget: t => {current = t;},
    getClearColor: c => c.set(0x112233), getClearAlpha: () => alpha,
    setClearColor: (c,a) => {alpha = a;}, getViewport: v => v.set(1,2,300,400),
    getScissor: v => v.set(3,4,200,300), getScissorTest: () => scissorTest,
    setScissorTest: t => {scissorTest = t;}, setViewport: () => {}, setScissor: () => {}, clear: () => {},
    render: (scene, camera) => {
      assert.equal(camera.isOrthographicCamera, true);
      assert.deepEqual(Array.from(scene.children[0].geometry.attributes.splatIndex.array).slice(0,2), [1,0]);
      assert.equal(scene.children[0].geometry.instanceCount, 2);
      assert.notEqual(scene.children[0].material, source.material);
      throw new Error('simulated GPU failure');
    }
  };
  assert.throws(() => captureTopViewSnapshot(THREE, {splatMesh: source, renderer}, 0, 1), /simulated GPU failure/);
  assert.equal(current, previous);
  assert.equal(scissorTest, true);
  assert.equal(alpha, .5);
  assert.equal(source.material.uniforms.orthographicMode.value, 0);
  assert.deepEqual(Array.from(source.geometry.attributes.splatIndex.array), [0,1,2]);
  // Successful readback must flip WebGL's bottom-up rows and undo alpha premultiplication.
  const previousDocument = globalThis.document;
  let imageData;
  globalThis.document = {createElement: () => ({getContext: () => ({
    createImageData: (w,h) => ({data: new Uint8ClampedArray(w*h*4)}),
    putImageData: data => {imageData = data;},
  })})};
  renderer.render = () => {};
  renderer.readRenderTargetPixels = (t,x,y,w,h,pixels) => {pixels.set([64,0,0,128]);};
  try {
    const snapshot = captureTopViewSnapshot(THREE, {splatMesh:source, renderer},0,1);
    assert.equal(snapshot.image.width,1024);
    assert.deepEqual(Array.from(imageData.data.slice(1023*1024*4,1023*1024*4+4)),[128,0,0,128]);
    assert.equal(current,previous);
  } finally {
    if (previousDocument === undefined) delete globalThis.document;
    else globalThis.document = previousDocument;
  }
});

test('image and walls share pan/zoom transform; plan hides image and image hides walls', () => {
  const image = {};
  const snapshot = {image, bounds: {minX:-2,maxX:2,minZ:-2,maxZ:2}};
  const walls = [{x1:-2,z1:-2,x2:2,z2:-2}];
  const draw = options => {
    const calls = [], strokes = [];
    const ctx = new Proxy({}, {get: (o,k) => {
      if (k === 'drawImage') return (...args) => calls.push({args, alpha:o.globalAlpha});
      if (k === 'stroke') return () => strokes.push(o.strokeStyle);
      return o[k] ?? (() => {});
    }, set: (o,k,v) => {o[k]=v; return true;}});
    const canvas = {width:300,height:300,getBoundingClientRect:()=>({width:300,height:300}),getContext:()=>ctx};
    renderFloorPlanCanvas(canvas, walls, [], null, null, {snapshot, ...options});
    return {calls,strokes};
  };
  const base = draw({imageOpacity:.4});
  assert.equal(base.calls[0].alpha,.4);
  assert.deepEqual(base.calls[0].args, [image,22.5,22.5,255,255]);
  const moved = draw({zoom:2,panX:10,panY:20});
  assert.deepEqual(moved.calls[0].args,[image,-95,-85,510,510]);
  assert.equal(draw({displayMode:'plan'}).calls.length,0);
  assert.ok(base.strokes.includes('#414952'));
  const photo = draw({displayMode:'image'});
  assert.equal(photo.calls[0].alpha,1);
  assert.ok(!photo.strokes.includes('#414952'));
  assert.ok(draw({displayMode:'image',snapshot:null}).strokes.includes('#414952'));
});
