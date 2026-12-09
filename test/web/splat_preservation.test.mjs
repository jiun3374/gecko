import test from 'node:test';
import assert from 'node:assert/strict';
import {readAnalysisPly,preserveAnalysisSplats,analyzeWithPreservedSplats} from '../../assets/web/lib/floor_plan_extractor.js';
import {extractPlyFloorPlan} from '../../assets/web/lib/floor_plan_extractor.js';
const identity=[1,0,0,0,0,1,0,0,0,0,1,0,0,0,0,1];
function fixture(points,alpha=10,wrongAxis=false) {
  const names=['x','y','z','opacity','scale_0','scale_1','scale_2','rot_0','rot_1','rot_2','rot_3'];
  const header=new TextEncoder().encode(`ply\nformat binary_little_endian 1.0\ncomment 한글 메타데이터\nelement vertex ${points.length}\n${names.map(n=>'property float '+n).join('\n')}\nend_header\n`);
  const buffer=new ArrayBuffer(header.length+points.length*44);new Uint8Array(buffer).set(header);
  const view=new DataView(buffer);
  points.forEach((p,i)=>[...p,Math.log(alpha/(255-alpha)),...((wrongAxis?[.003,.06,.06]:[.06,.06,.003]).map(Math.log)),1,0,0,0]
    .forEach((v,k)=>view.setFloat32(header.length+i*44+k*4,v,true)));
  return buffer;
}
const wall=[];for(let x=-1;x<=1;x+=.07)for(let y=.2;y<=1.8;y+=.07)wall.push([x,y,1]);

test('analysis PLY parser reads low alpha, log scales and world transforms with UTF-8 comments',()=>{
  const matrix=[...identity];matrix[12]=3;
  const p=readAnalysisPly(fixture([[1,2,3]]),matrix);
  assert.deepEqual(p.point(0),[4,2,3]);
  assert.ok(p.alpha(0)>=9 && p.alpha(0)<=10);
  assert.ok(p.shape(0).flatness<.1);
  assert.ok(Math.abs(p.shape(0).normal[2]-1)<1e-6);
});

test('planar low-alpha wall evidence is retained but isolated floaters and conflicting axes are rejected',()=>{
  const points=[...wall,[7,7,7]];
  const good=preserveAnalysisSplats(readAnalysisPly(fixture(points)),wall,0,1);
  assert.ok(good.points.length>100);
  assert.ok(!good.points.some(p=>p[0]>6));
  const bad=preserveAnalysisSplats(readAnalysisPly(fixture(wall,10,true)),wall,0,1);
  assert.equal(bad.points.length,0);
  assert.ok(bad.stats.shapeRejected>0);
});

test('analysis rejects truncated or unsupported PLY and does not retain below-threshold data',()=>{
  const buffer=fixture(wall,2);
  assert.equal(preserveAnalysisSplats(readAnalysisPly(buffer),wall,0,1).points.length,0);
  assert.throws(()=>readAnalysisPly(buffer.slice(0,buffer.byteLength-1)),/유효하지/);
  assert.throws(()=>readAnalysisPly(new TextEncoder().encode('ply\nformat ascii 1.0\nend_header\n').buffer),/binary_little_endian/);
});

test('preservation never replaces baseline walls with lower-confidence geometry',()=>{
  const baseline=extractPlyFloorPlan(wall,0);
  const result=analyzeWithPreservedSplats(fixture(wall),wall,0,identity);
  assert.deepEqual(result.walls.slice(0,baseline.walls.length),baseline.walls);
  assert.ok(result.diagnostics.preservation.retainedSample>0);
  assert.ok(result.walls.filter(w=>w.method==='preserved-splats').every(w=>w.inferred));
});

test('Gaussian normal directions follow the inverse-transpose world transform',()=>{
  const normalMatrix=[0,0,-1,0,1,0,1,0,0];
  const parsed=readAnalysisPly(fixture([[0,1,1]]),identity,normalMatrix);
  assert.ok(Math.abs(parsed.shape(0).normal[0]-1)<1e-6);
});
