"""job 1개를 처음부터 끝까지 실행: 전처리 -> COLMAP -> 학습 -> 내보내기 -> 시점별 품질.

컨테이너 안에서 실행된다: python -m pipeline /workspace/job
"""

from __future__ import annotations

import shutil
import sys
import time
import traceback
from pathlib import Path

from .config import JobConfig
from .context import JobContext, PipelineError, log
from .export import run_export
from .layout import JobLayout, write_status
from .preprocess import run_preprocess
from .quality import compute as score_views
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
        # 결과 폴더는 여기서 한 번만 비운다. 학습 중에 cameras.json 과 미리보기가 먼저 생기고, 내보내기가 나머지를 채운다
        shutil.rmtree(layout.result_dir, ignore_errors=True)
        layout.result_dir.mkdir(parents=True)
        ctx.status("preprocessing", 0.05, "영상에서 프레임 추출 중" if cfg.input_mode == "video" else "업로드된 사진 정리 중")
        timed("preprocess", run_preprocess, ctx)
        timed("sfm", run_sfm, ctx)
        result = timed("train", train, ctx)
        ctx.report["train"] = result.stats
        timed("export", run_export, ctx, result)
        timed("quality", _score_views, ctx)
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


def _score_views(ctx: JobContext) -> None:
    """시점별 품질 점수. 결과물은 이미 다 나왔으므로 실패해도 작업은 완료로 두고 경고만 남긴다."""
    ctx.status("exporting", 0.97, "시점별 품질 계산 중")
    try:
        q = score_views(ctx.layout)
        ctx.report["view_quality"] = {"median_psnr": q["median_psnr"], "view_count": q["view_count"]}
    except Exception as e:  # noqa: BLE001
        traceback.print_exc()
        ctx.warn(f"시점별 품질 계산 실패 (결과물에는 영향 없음): {e}")


def main() -> None:
    if len(sys.argv) != 2:
        print("사용법: python -m pipeline <job_dir>")
        sys.exit(2)
    sys.exit(run_job(Path(sys.argv[1]).resolve()))


if __name__ == "__main__":
    main()
