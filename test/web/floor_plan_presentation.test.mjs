import test from 'node:test';
import assert from 'node:assert/strict';
import {chooseMapRotation,mapProjection,softenMapPixels,trimWallOvershoots,imageBoundarySegments} from '../../assets/web/lib/floor_plan_view.js';
import {renderFloorPlanCanvas} from '../../assets/web/lib/floor_plan_view.js';

test('map rotates the longest observed wall horizontally without altering source geometry',()=>{
  const walls=[{x1:0,z1:0,x2:4,z2:2},{x1:0,z1:0,x2:20,z2:20,inferred:true}];
  const before=JSON.stringify(walls);
  const angle=chooseMapRotation(walls);
  const p=mapProjection(walls,[],null,400,400,1,{mapRotation:angle});
  assert.ok(Math.abs(p.worldToCanvas(0,0)[1]-p.worldToCanvas(4,2)[1])<1e-8);
  assert.equal(JSON.stringify(walls),before);
  assert.equal(chooseMapRotation([]),0);
  assert.ok(Math.abs(chooseMapRotation([{x1:4,z1:2,x2:0,z2:0}])-angle)<1e-12);
});

test('shared image/point projection keeps pan in screen pixels and zoom around map center',()=>{
  const snapshot={bounds:{minX:-2,maxX:2,minZ:-2,maxZ:2}};
  const angle=.4;
  const base=mapProjection([],[],snapshot,300,300,2,{mapRotation:angle});
  const moved=mapProjection([],[],snapshot,300,300,2,{mapRotation:angle,zoom:2,panX:10,panY:-5});
  const a=base.worldToCanvas(1,1),b=moved.worldToCanvas(1,1);
  assert.ok(Math.abs(b[0]-(150+(a[0]-150)*2+20))<1e-8);
  assert.ok(Math.abs(b[1]-(150+(a[1]-150)*2-10))<1e-8);
});

test('image cleanup preserves central RGB and only fades the rim',()=>{
  const data=new Uint8ClampedArray(20*20*4);
  for(let i=0;i<data.length;i+=4)data.set([255,20,0,255],i);
  softenMapPixels(data,20,20);
  assert.equal(data[3],0);
  const i=(10*20+10)*4;
  assert.equal(data[i+3],255);
  assert.deepEqual(Array.from(data.slice(i,i+3)),[255,20,0]);
});

test('rotated image, position, view cone and compass agree; wall width is bounded under zoom',()=>{
  const render=zoom=>{
    const moves=[],arcs=[],strokes=[],rotations=[];
    const ctx=new Proxy({}, {get:(o,k)=>{
      if(k==='moveTo')return (x,y)=>moves.push([x,y]);
      if(k==='arc')return (...a)=>arcs.push(a);
      if(k==='stroke')return ()=>strokes.push([o.strokeStyle,o.lineWidth]);
      if(k==='rotate')return a=>rotations.push(a);
      return o[k]??(()=>{});
    },set:(o,k,v)=>{o[k]=v;return true;}});
    const canvas={getBoundingClientRect:()=>({width:300,height:300}),getContext:()=>ctx};
    renderFloorPlanCanvas(canvas,[{x1:-1,z1:-1,x2:1,z2:1}],[],[0,0,0],[0,0,-1],{
      mapRotation:Math.PI/4,zoom,compact:true,snapshot:{image:{},bounds:{minX:-2,maxX:2,minZ:-2,maxZ:2}}
    });
    assert.equal(rotations[0],Math.PI/4);
    const cone=arcs.find(a=>a[2]===24);
    assert.ok(Math.abs((cone[3]+cone[4])/2+Math.PI/4)<1e-8);
    const badge=arcs.find(a=>a[2]===14);
    const tip=moves.at(-1);
    assert.ok(tip[0]>badge[0] && tip[1]<badge[1]);
    return strokes.find(s=>s[0]==='#414952')[1];
  };
  assert.equal(render(1),3.6);
  assert.equal(render(10),3.6);
});

test('short crossing overshoots are trimmed to the intersection without editing input',()=>{
  for (const unit of [.25,1,3]) {
    const walls=[{x1:-.15*unit,z1:0,x2:3*unit,z2:0,source:'splat'},
      {x1:0,z1:-.15*unit,x2:0,z2:3*unit,source:'splat'}];
    const before=JSON.stringify(walls);
    const result=trimWallOvershoots(walls,unit);
    assert.ok(Math.abs(result[0].x1)<1e-10);
    assert.ok(Math.abs(result[1].z1)<1e-10);
    assert.equal(JSON.stringify(walls),before);
  }
});

test('cleanup preserves long extensions, door gaps and AR/manual geometry',()=>{
  const vertical={x1:0,z1:-1,x2:0,z2:1};
  const long={x1:-1,z1:0,x2:3,z2:0};
  const gap={x1:.1,z1:0,x2:3,z2:0};
  const manual={x1:-.1,z1:0,x2:3,z2:0,source:'manual'};
  const ar={...manual,source:'ar'};
  for (const wall of [long,gap,manual,ar]) assert.deepEqual(trimWallOvershoots([wall,vertical])[0],wall);
});

const rectangle = [
  {x1:0,z1:0,x2:3,z2:0},{x1:3,z1:0,x2:3,z2:3},
  {x1:3,z1:3,x2:0,z2:3},{x1:0,z1:3,x2:0,z2:0},
];
test('image masking uses outer walls and ignores an interior partition',()=>{
  const segments=imageBoundarySegments([...rectangle,{x1:1.5,z1:.2,x2:1.5,z2:2.8}]);
  assert.equal(segments.length,4);
  assert.equal(imageBoundarySegments([rectangle[0]]).length,0);
});

test('image masking removes outside spill while preserving inside colors and opening gaps',()=>{
  const size=100,bounds={minX:-1,maxX:4,minZ:-1,maxZ:4};
  const data=new Uint8ClampedArray(size*size*4).fill(255);
  softenMapPixels(data,size,size,bounds,rectangle);
  const at=(x,z)=>data[(Math.floor((z+1)/5*size)*size+Math.floor((x+1)/5*size))*4+3];
  assert.equal(at(1.5,1.5),255);
  assert.equal(at(1.5,-.4),0);
  const gapWalls=[...rectangle.slice(1),{x1:0,z1:0,x2:1.2,z2:0},{x1:1.8,z1:0,x2:3,z2:0}];
  data.fill(255);
  softenMapPixels(data,size,size,bounds,gapWalls);
  assert.equal(at(1.5,-.4),255);
});
