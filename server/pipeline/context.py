"""파이프라인 단계들이 공유하는 실행 컨텍스트 (상태 기록, 리포트, 외부 명령 실행)."""

from __future__ import annotations

import re
import shlex
import subprocess
import sys
import time
from dataclasses import dataclass, field

from .config import JobConfig
from .layout import JobLayout, now_iso, write_json_atomic, write_status


class PipelineError(RuntimeError):
    """사용자에게 그대로 보여줄 수 있는 실패 사유."""


@dataclass
class JobContext:
    layout: JobLayout
    cfg: JobConfig
    stage_name: str = "queued"
    report: dict = field(default_factory=dict)
    _last_status_write: float = 0.0

    # ---------- 상태 ----------
    def status(self, stage: str, progress: float, message: str, *, throttle: float = 0.0) -> None:
        now = time.monotonic()
        if throttle and stage == self.stage_name and now - self._last_status_write < throttle:
            return
        self.stage_name = stage
        self._last_status_write = now
        write_status(self.layout, "running", stage, progress, message)
        if not throttle:
            log(f"[{stage} {progress:.0%}] {message}")

    # ---------- 리포트 ----------
    def warn(self, message: str) -> None:
        log(f"[경고] {message}")
        self.report.setdefault("warnings", []).append(message)

    def save_report(self) -> None:
        self.report["updated_at"] = now_iso()
        write_json_atomic(self.layout.report, self.report)


def log(message: str) -> None:
    print(message, flush=True)


def run(cmd: list[str], *, capture: bool = False) -> str:
    """외부 명령 실행. capture=True면 stdout+stderr를 문자열로 돌려준다.

    실패하면 마지막 출력 몇 줄을 담아 PipelineError.
    """
    log("$ " + shlex.join(cmd))
    proc = subprocess.run(
        cmd,
        stdout=subprocess.PIPE if capture else None,
        stderr=subprocess.STDOUT if capture else None,
        text=True,
    )
    output = proc.stdout or ""
    if proc.returncode != 0:
        if output:
            sys.stdout.write(output)
        tail = output.strip().splitlines()[-3:]
        name = " ".join(cmd[:2])
        raise PipelineError(f"{name} 실패 (exit {proc.returncode}) {' / '.join(tail)}".strip())
    return output


_PROGRESS_RE = re.compile(r"(\d+)/(\d+) \[")


def run_with_progress(cmd: list[str], on_progress) -> None:
    """tqdm 진행 표시(`123/7000 [`)를 파싱해 on_progress(done, total)를 호출.

    tqdm은 \\r로 같은 줄을 계속 덮어쓰므로 그대로 로그에 쓰면 파일이 비대해진다.
    진행 줄은 1% 단위로만 기록하고 나머지 출력은 그대로 흘려보낸다.
    """
    log("$ " + shlex.join(cmd))
    proc = subprocess.Popen(cmd, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    assert proc.stdout is not None
    buf = b""
    last_pct = -1
    tail: list[str] = []

    def handle(line: str) -> None:
        nonlocal last_pct
        m = _PROGRESS_RE.search(line)
        if m:
            done, total = int(m.group(1)), int(m.group(2))
            pct = done * 100 // max(total, 1)
            if pct != last_pct:
                last_pct = pct
                on_progress(done, total)
                log(line)
            return
        if line.strip():
            log(line)
            tail.append(line)
            del tail[:-5]

    while chunk := proc.stdout.read1(65536):
        buf += chunk
        parts = re.split(rb"[\r\n]", buf)
        buf = parts.pop()
        for part in parts:
            handle(part.decode("utf-8", "replace"))
    if buf:
        handle(buf.decode("utf-8", "replace"))

    if proc.wait() != 0:
        raise PipelineError(f"학습 실패 (exit {proc.returncode}) {' / '.join(tail)}")
