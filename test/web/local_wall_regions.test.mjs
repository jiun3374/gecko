import test from 'node:test';
import assert from 'node:assert/strict';
import {extractLocalWallRegions} from '../../assets/web/lib/wall_geometry.js';
import {extractPlyFloorPlan} from '../../assets/web/lib/floor_plan_extractor.js';

const wall=(from,to,scale=1)=>{
  const p=[];
  for(let x=from;x<=to;x+=.045)for(let y=.3;y<=1.8;y+=.07) p.push([x*scale,y*scale,(1+Math.sin(x*13+y*7)*.008)*scale]);
  return p;
};

test('local patches connect noisy vertical wall pieces into tentative evidence at multiple scales',()=>{
  for(const unit of [.3,1,3]) {
    const result=extractLocalWallRegions(wall(-2,2,unit),0,2.4*unit,unit);
    assert.ok(result.walls.some(w=>Math.hypot(w.x2-w.x1,w.z2-w.z1)>3.5*unit));
    assert.ok(result.walls.every(w=>w.inferred));
    assert.ok(result.diagnostics.verticalPatches>0);
  }
});

test('local regions preserve an unobserved opening between wall sections',()=>{
  const r=extractLocalWallRegions([...wall(-2,-.4),...wall(.4,2)],0,2.4,1);
  assert.ok(r.walls.length>=2);
  assert.ok(r.walls.every(w=>!(Math.min(w.x1,w.x2)<-.4 && Math.max(w.x1,w.x2)>.4)));
});

test('local patches reject a horizontal tabletop and diagnostics distinguish displayed candidates',()=>{
  const table=[];
  for(let x=-2;x<=2;x+=.06)for(let z=-1;z<=1;z+=.06)table.push([x,1,z]);
  assert.equal(extractLocalWallRegions(table,0,2.4,1).walls.length,0);
  const result=extractPlyFloorPlan(wall(-2,2),0);
  assert.ok(result.debugWalls.length>0);
  assert.equal(result.diagnostics.candidateCount,result.debugWalls.length);
  assert.equal(result.diagnostics.rejectedCandidates,result.debugWalls.filter(w=>!w.accepted).length);
  assert.ok(result.debugWalls.every(w=>typeof w.reason==='string'));
});
