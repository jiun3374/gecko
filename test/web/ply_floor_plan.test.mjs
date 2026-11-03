import test from 'node:test';
import assert from 'node:assert/strict';
import {spatialSplatSample,extractPlyFloorPlan} from '../../assets/web/lib/floor_plan_extractor.js';

test('spatial sampling preserves a sparse wall beside a densely duplicated object',()=>{
  const dense=Array.from({length:5000},()=>[0,1,0]);
  const wall=Array.from({length:60},(_,i)=>[2,i*.02,1]);
  const points=[...dense,...wall];
  const a=spatialSplatSample(points.length,i=>points[i],1000);
  const reversed=[...points].reverse();
  const b=spatialSplatSample(reversed.length,i=>reversed[i],1000);
  assert.ok(a.filter(p=>p[0]===2).length>30);
  assert.equal(a.filter(p=>p[0]===0).length,1);
  assert.deepEqual(a,b);
});

test('spatial sampling is bounded and ignores invalid centers',()=>{
  const p=Array.from({length:30000},(_,i)=>[i%100,Math.floor(i/100)%100,Math.floor(i/10000)]);
  p.push([NaN,0,0]);
  const r=spatialSplatSample(p.length,i=>p[i],500);
  assert.ok(r.length<=500 && r.length>50);
  assert.ok(r.every(p=>p.every(Number.isFinite)));
  assert.deepEqual(spatialSplatSample(0,()=>[]),[]);
});

test('PLY height bands preserve a synthetic room at different coordinate scales',()=>{
  for (const scale of [.3,1,3]) {
    const points=[];
    for(let t=-2;t<=2;t+=.08) for(let y=0;y<=2.4;y+=.12) {
      points.push([t*scale,y*scale,-2*scale],[t*scale,y*scale,2*scale],[-2*scale,y*scale,t*scale],[2*scale,y*scale,t*scale]);
    }
    const r=extractPlyFloorPlan(points,0);
    assert.equal(r.walls.length,4,`scale ${scale}`);
    assert.ok(r.walls.every(w=>!w.inferred));
  }
});

test('multi-height extraction does not turn random volume or a single-height table into walls',()=>{
  let seed=17;
  const rand=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  const volume=Array.from({length:3000},()=>[(rand()-.5)*4,rand()*2.4,(rand()-.5)*4]);
  assert.equal(extractPlyFloorPlan(volume,0).walls.length,0);
  const table=[];
  for(let x=-2;x<=2;x+=.06)for(let z=-1;z<=1;z+=.06)table.push([x,1,z]);
  assert.equal(extractPlyFloorPlan(table,0).walls.length,0);
  assert.deepEqual(extractPlyFloorPlan([],0).walls,[]);
});

test('background PLY worker returns results and reports malformed input without crashing',async t=>{
  const {Worker}=await import('node:worker_threads');
  const {once}=await import('node:events');
  const url=new URL('../../assets/web/lib/ply_floor_plan_worker.js',import.meta.url).href;
  const worker=new Worker(`const {parentPort}=require('node:worker_threads');
    globalThis.self={postMessage:value=>parentPort.postMessage(value)};
    import(${JSON.stringify(url)}).then(()=>parentPort.on('message',data=>self.onmessage({data})));`,{eval:true});
  t.after(()=>worker.terminate());
  worker.postMessage({points:[],floorY:0});
  const [empty]=await once(worker,'message');
  assert.deepEqual(empty.result.walls,[]);
  worker.postMessage({points:null,floorY:0});
  const [invalid]=await once(worker,'message');
  assert.equal(typeof invalid.error,'string');
  worker.postMessage({points:Array.from({length:30},()=>[0,1,0]),floorY:0,plyUrl:'data:application/octet-stream,bad-ply'});
  const [fallback]=await once(worker,'message');
  assert.ok(Array.isArray(fallback.result.walls));
  assert.equal(typeof fallback.result.diagnostics.preservation.error,'string');
});
