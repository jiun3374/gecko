"""job 1개를 처음부터 끝까지 실행: 전처리 -> COLMAP -> 학습 -> 내보내기.

컨테이너 안에서 실행된다: python -m pipeline /workspace/job
"""

from __future__ import annotations

import sys
import time
import traceback
from pathlib import Path

from .config import JobConfig
from .context import JobContext, PipelineError, log
from .export import run_export
from .layout import JobLayout, write_status
from .preprocess import run_preprocess
from .sfm import run_sfm
from .trainers import get_trainer


def run_job(job_dir: Path) -> int:
    layout = JobLayout(job_dir)
    cfg = JobConfig.load(layout)
    ctx = JobContext(layout, cfg)
    ctx.report = {"job_id": layout.job_id, "config": cfg.to_dict(), "input": {}, "timings_sec": {}}
    log(f"[INFO] job={layout.job_id} config={cfg.to_dict()}")

    def timed(name, fn, *args):
        t0 = time.monotonic()
        try:
            return fn(*args)
        finally:
            ctx.report["timings_sec"][name] = round(time.monotonic() - t0, 1)
            ctx.save_report()

    try:
        train = get_trainer(cfg.trainer)
        ctx.status("preprocessing", 0.05, "영상에서 프레임 추출 중" if cfg.input_mode == "video" else "업로드된 사진 정리 중")
        timed("preprocess", run_preprocess, ctx)
        timed("sfm", run_sfm, ctx)
        result = timed("train", train, ctx)
        ctx.report["train"] = result.stats
        timed("export", run_export, ctx, result)
    except Exception as e:  # noqa: BLE001 - 어떤 실패든 status.json 에 남겨야 Flutter 가 멈추지 않는다
        message = str(e) if isinstance(e, PipelineError) else f"내부 오류: {type(e).__name__}: {e}"
        traceback.print_exc()
        ctx.report["error"] = message
        ctx.save_report()
        write_status(layout, "failed", ctx.stage_name, 0.0, message)
        return 1

    ctx.report["timings_sec"]["total"] = round(sum(ctx.report["timings_sec"].values()), 1)
    ctx.save_report()
    warnings = ctx.report.get("warnings", [])
    message = "completed successfully" if not warnings else f"completed with {len(warnings)} warning(s)"
    write_status(layout, "completed", "exporting", 1.0, message)
    log(f"[OK] 완료: {layout.job_id} ({ctx.report['timings_sec']['total']}s)")
    return 0


def main() -> None:
    if len(sys.argv) != 2:
        print("사용법: python -m pipeline <job_dir>")
        sys.exit(2)
    sys.exit(run_job(Path(sys.argv[1]).resolve()))


if __name__ == "__main__":
    main()
