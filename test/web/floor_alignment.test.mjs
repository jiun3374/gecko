import test from 'node:test';
import assert from 'node:assert/strict';
import {estimateFloorAlignment} from '../../assets/web/lib/wall_geometry.js';
import {quatFromTo,rotateVec} from '../../assets/web/lib/scene_math.js';
import {extractFloorPlan} from '../../assets/web/lib/floor_plan_extractor.js';

test('standalone PLY: tilted Z-up floor is aligned to Y-up with correct floor height',()=>{
  const q=quatFromTo([0,1,0],[.08,.29,-.954]);
  const original=[];
  for(let x=-2;x<=2;x+=.12) for(let z=-1.5;z<=1.5;z+=.12) original.push([x,-.5,z]);
  for(let x=-1.8;x<=1.8;x+=.15) for(let y=-.3;y<=1.5;y+=.15) original.push([x,y,1.5]);
  const rotated=original.map(p=>rotateVec(q,p));
  const alignment=estimateFloorAlignment(rotated);
  assert.ok(alignment);
  const restore=quatFromTo(alignment.up,[0,1,0]);
  for(let i=0;i<700;i++) assert.ok(Math.abs(rotateVec(restore,rotated[i])[1]+.5)<.02);
  assert.ok(Math.abs(alignment.floorY+.5)<.02);
  assert.deepEqual(estimateFloorAlignment(rotated),alignment);
});

test('floor alignment does not invent a floor for too few points or a line',()=>{
  assert.equal(estimateFloorAlignment([[0,0,0]]),null);
  assert.equal(estimateFloorAlignment(Array.from({length:200},(_,i)=>[i*.01,0,0])),null);
});

test('lower wall evidence is retained when the upper wall is sparsely reconstructed',()=>{
  const p=[];
  for(let x=-2;x<=2;x+=.04) for(let y=.3;y<=.85;y+=.08) p.push([x,y,1]);
  const r=extractFloorPlan(p,0,{minH:.25,maxH:1.8});
  assert.equal(r.walls.length,1);
  assert.ok(Math.hypot(r.walls[0].x2-r.walls[0].x1,r.walls[0].z2-r.walls[0].z1)>3.8);
});
