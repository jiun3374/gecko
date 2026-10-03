"""GPU 작업 큐. job을 한 번에 하나씩 gs-pipeline 컨테이너로 실행한다.

GPU가 1장이라 동시에 돌리면 메모리 부족으로 둘 다 실패하거나 느려진다.
상태는 job 폴더(status.json)에만 있으므로 API를 재시작해도 대기/실행 중이던 job을 다시 줄 세운다.

수동 실행: python api/worker.py <job_id>
"""

from __future__ import annotations

import os
import queue
import subprocess
import sys
import threading
import time
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(BASE_DIR))

from pipeline.layout import JobLayout, read_json, write_status  # noqa: E402

JOBS_DIR = Path(os.environ.get("GS_JOBS_DIR", BASE_DIR / "jobs"))
IMAGE = os.environ.get("GS_IMAGE", "gs-pipeline:4")
GPUS = os.environ.get("GS_GPUS", "all")
CANCELLED_MESSAGE = "사용자가 취소함"


def _host_tz() -> str:
    """호스트 시간대를 POSIX TZ 문자열로 (컨테이너에 tzdata 가 없어도 동작). 예: KST -> UTC-09:00"""
    offset = -(time.altzone if time.localtime().tm_isdst else time.timezone)
    sign = "-" if offset >= 0 else "+"  # POSIX TZ 는 부호가 반대
    return f"UTC{sign}{abs(offset) // 3600:02d}:{abs(offset) % 3600 // 60:02d}"


def container_name(job_id: str) -> str:
    return f"gsjob_{job_id}"


def docker_command(layout: JobLayout) -> list[str]:
    container_job = f"/workspace/jobs/{layout.job_id}"  # 폴더 이름 = job_id 가 되도록 같은 이름으로 마운트
    cmd = [
        "docker", "run", "--rm",
        "--name", container_name(layout.job_id),
        "--gpus", GPUS,
        "--shm-size", "8g",  # torch DataLoader worker 공유메모리 (기본 64MB면 학습 중 죽는다)
        "-e", f"TZ={_host_tz()}",
        "-v", f"{layout.root}:{container_job}",
        "-v", f"{BASE_DIR / 'pipeline'}:/opt/gs_docker/pipeline:ro",
    ]
    if hasattr(os, "getuid"):  # 컨테이너가 만든 파일이 root 소유가 되지 않도록
        cmd += ["--user", f"{os.getuid()}:{os.getgid()}"]
    return cmd + [IMAGE, "python", "-m", "pipeline", container_job]


def run_job(job_id: str, is_cancelled=lambda: False) -> None:
    layout = JobLayout(JOBS_DIR / job_id)
    try:
        has_image = subprocess.run(["docker", "image", "inspect", IMAGE], capture_output=True).returncode == 0
    except FileNotFoundError:
        has_image = False
    if not has_image:
        write_status(layout, "failed", "queued", 0.0,
                     f"도커 이미지 {IMAGE} 가 없습니다 (또는 Docker 미실행). 서버에서 bash scripts/build_image.sh 실행 필요")
        return
    subprocess.run(["docker", "rm", "-f", container_name(job_id)], capture_output=True)  # 재시작 전 남은 컨테이너 정리
    if is_cancelled():  # 컨테이너가 뜨기 직전에 취소된 경우
        return

    with layout.stdout_log.open("a", encoding="utf-8") as out, layout.stderr_log.open("a", encoding="utf-8") as err:
        try:
            code = subprocess.run(docker_command(layout), stdout=out, stderr=err).returncode
        except FileNotFoundError:
            code = -1
            err.write("docker 명령을 찾을 수 없음\n")

    last = read_json(layout.status, {}) or {}
    if last.get("status") not in ("completed", "failed"):  # 컨테이너가 status 를 못 쓰고 죽은 경우 (OOM, docker 오류 등)
        write_status(layout, "failed", last.get("stage", "queued"), 0.0,
                     f"파이프라인이 비정상 종료됨 (exit {code}). /jobs/{job_id}/log 확인")


class JobQueue:
    def __init__(self) -> None:
        self._queue: "queue.Queue[str]" = queue.Queue()
        self.current: str | None = None
        self._cancelled: set[str] = set()
        self._thread = threading.Thread(target=self._loop, name="gpu-worker", daemon=True)

    def start(self) -> None:
        pending = []
        for d in JOBS_DIR.iterdir() if JOBS_DIR.exists() else []:
            status = (read_json(d / "status.json", {}) or {}).get("status")
            if status in ("queued", "running") and (d / "meta.json").exists():
                pending.append(((read_json(d / "meta.json", {}) or {}).get("created_at", ""), d.name))
        for _, job_id in sorted(pending):
            write_status(JobLayout(JOBS_DIR / job_id), "queued", "queued", 0.0, "서버 재시작으로 다시 대기 중")
            self._queue.put(job_id)
        self._thread.start()

    def submit(self, job_id: str) -> None:
        self._queue.put(job_id)

    def position(self, job_id: str) -> int | None:
        """0 = 실행 중, n = 앞에 n-1개 대기, None = 큐에 없음"""
        if job_id == self.current:
            return 0
        with self._queue.mutex:
            pending = list(self._queue.queue)
        return pending.index(job_id) + 1 if job_id in pending else None

    def size(self) -> int:
        return self._queue.qsize()

    def cancel(self, job_id: str) -> bool:
        """대기 중이면 줄에서 빼고, 실행 중이면 컨테이너를 멈춘다. 취소할 게 없으면 False."""
        with self._queue.mutex:
            queued = job_id in self._queue.queue
            if queued:
                self._queue.queue.remove(job_id)
        if queued:
            write_status(JobLayout(JOBS_DIR / job_id), "cancelled", "queued", 0.0, CANCELLED_MESSAGE)
            return True
        if job_id == self.current:
            self._cancelled.add(job_id)
            subprocess.run(["docker", "stop", "-t", "5", container_name(job_id)], capture_output=True)
            return True
        return False

    def _loop(self) -> None:
        while True:
            job_id = self._queue.get()
            self.current = job_id
            layout = JobLayout(JOBS_DIR / job_id)
            # 이 스레드가 예외로 죽으면 이후 job 이 전부 멈추므로, 상태 기록 실패까지 모두 삼킨다
            try:
                run_job(job_id, is_cancelled=lambda: job_id in self._cancelled)
            except Exception as e:  # noqa: BLE001
                _safe_status(layout, "failed", "queued", f"worker 오류: {e}")
            finally:
                if job_id in self._cancelled:  # 멈춘 컨테이너 때문에 failed 로 적힌 상태를 취소로 바로잡는다
                    self._cancelled.discard(job_id)
                    stage = (read_json(layout.status, {}) or {}).get("stage", "queued")
                    _safe_status(layout, "cancelled", stage, CANCELLED_MESSAGE)
                self.current = None


def _safe_status(layout: JobLayout, status: str, stage: str, message: str) -> None:
    try:
        write_status(layout, status, stage, 0.0, message)
    except Exception as e:  # noqa: BLE001
        print(f"[worker] status 기록 실패 {layout.job_id}: {e}", file=sys.stderr, flush=True)


if __name__ == "__main__":
    if len(sys.argv) != 2:
        print("사용법: python api/worker.py <job_id>")
        sys.exit(2)
    run_job(sys.argv[1])
    print(read_json(JobLayout(JOBS_DIR / sys.argv[1]).status))
