import { extractPlyFloorPlan, analyzeWithPreservedSplats } from './floor_plan_extractor.js';

self.onmessage = async ({data}) => {
  try {
    if (data.plyUrl) {
      const controller=new AbortController();
      const timer=setTimeout(()=>controller.abort(),30000);
      try {
        const response=await fetch(data.plyUrl,{signal:controller.signal});
        if(!response.ok)throw new Error(`PLY 응답 ${response.status}`);
        const buffer=await response.arrayBuffer();
        self.postMessage({result:analyzeWithPreservedSplats(buffer,data.points,data.floorY,data.matrix,data.normalMatrix)});
      } catch(error) {
        const result=extractPlyFloorPlan(data.points,data.floorY);
        result.diagnostics.preservation={error:error.message};
        self.postMessage({result});
      } finally {clearTimeout(timer);}
    } else self.postMessage({result:extractPlyFloorPlan(data.points,data.floorY)});
  } catch (error) {
    self.postMessage({error:error.message || String(error)});
  }
};
