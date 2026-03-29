# 실제 작업 처리 
# 영상 -> 프레임 단위로 사진 추출

from pathlib import Path
import subprocess
import shutil

from backend.job_store import save_status

# =========================
# 경로 설정 (네 PC에 맞게 수정)
# =========================

FFMPEG_CMD = r"C:\Users\Hogang\Desktop\gs_work\tools\ffmpeg\bin\ffmpeg.exe"
COLMAP_CMD = r"C:\Users\Hogang\Desktop\gs_work\tools\Colmap\colmap-x64-windows-cuda\bin\colmap.exe"
GAUSSIAN_PYTHON = r"C:\Users\Hogang\anaconda3\envs\gaussian_splatting\python.exe"
GAUSSIAN_TRAIN = r"C:\Users\Hogang\Desktop\gs_work\tools\gaussian-splatting\train.py"

# 프레임 추출 속도
FRAME_FPS = 6

# 가우시안 학습 반복 수
TRAIN_ITERATIONS = 7000

def run_command(cmd, cwd=None):
    """
    외부 명령어 실행 공통 함수
    실패하면 예외를 발생시켜서 상위 try/except에서 잡히게 함
    """
    result = subprocess.run(
        cmd,
        cwd=cwd,
        capture_output=True,
        text=True,
        check=True
    )
    return result


def run_ffmpeg(video_path: Path, frames_dir: Path):
    """
    업로드된 영상에서 프레임 이미지 추출
    """
    frames_dir.mkdir(parents=True, exist_ok=True)

    cmd = [
        FFMPEG_CMD,
        "-i", str(video_path),
        "-vf", f"fps={FRAME_FPS}",
        str(frames_dir / "image_%03d.jpg")
    ]

    run_command(cmd)


def prepare_scene_input(frames_dir: Path, scene_input_dir: Path):
    """
    ffmpeg로 추출한 프레임들을 scene/input 으로 복사
    """
    scene_input_dir.mkdir(parents=True, exist_ok=True)

    image_files = list(frames_dir.glob("*.jpg")) + list(frames_dir.glob("*.png"))
    if not image_files:
        raise RuntimeError("frames 폴더에 이미지가 없습니다. ffmpeg 추출 실패 가능성 있음.")

    for image_path in image_files:
        shutil.copy2(image_path, scene_input_dir / image_path.name)


def run_colmap(scene_dir: Path):
    """
    COLMAP 실행
    흐름:
    1) feature_extractor
    2) exhaustive_matcher
    3) mapper
    4) image_undistorter

    결과적으로 train.py가 읽을 수 있는
    - scene/images
    - scene/sparse/0
    구조를 만드는 목적
    """
    input_dir = scene_dir / "input"
    distorted_dir = scene_dir / "distorted"
    distorted_sparse_dir = distorted_dir / "sparse"
    sparse_dir = scene_dir / "sparse"
    database_path = distorted_dir / "database.db"

    distorted_dir.mkdir(parents=True, exist_ok=True)
    distorted_sparse_dir.mkdir(parents=True, exist_ok=True)
    sparse_dir.mkdir(parents=True, exist_ok=True)

    image_files = list(input_dir.glob("*.jpg")) + list(input_dir.glob("*.png"))
    if not image_files:
        raise RuntimeError("scene/input 폴더에 이미지가 없습니다.")

    # 1. 특징점 추출
    run_command([
        COLMAP_CMD,
        "feature_extractor",
        "--database_path", str(database_path),
        "--image_path", str(input_dir),
        "--ImageReader.single_camera", "1",
        "--FeatureExtraction.use_gpu", "1",
    ])

    # 2. 매칭
    run_command([
        COLMAP_CMD,
        "exhaustive_matcher",
        "--database_path", str(database_path),
        "--FeatureMatching.use_gpu", "1",
    ])

    # 3. sparse reconstruction
    run_command([
        COLMAP_CMD,
        "mapper",
        "--database_path", str(database_path),
        "--image_path", str(input_dir),
        "--output_path", str(distorted_sparse_dir)
    ])

    # mapper 결과는 보통 distorted/sparse/0 에 생성됨
    mapper_result_dir = distorted_sparse_dir / "0"
    if not mapper_result_dir.exists():
        raise RuntimeError("COLMAP mapper 결과가 없습니다. distorted/sparse/0 생성 실패")

    # 4. 이미지 undistort
    run_command([
        COLMAP_CMD,
        "image_undistorter",
        "--image_path", str(input_dir),
        "--input_path", str(mapper_result_dir),
        "--output_path", str(scene_dir),
        "--output_type", "COLMAP"
    ])

    # 최종 학습 전 체크
    final_images_dir = scene_dir / "images"
    final_sparse_dir = scene_dir / "sparse"
    final_sparse_zero = final_sparse_dir / "0"

    if not final_images_dir.exists():
        raise RuntimeError("최종 images 폴더가 없습니다. image_undistorter 결과 확인 필요")

    # scene/sparse 바로 아래에 bin 파일이 있으면 sparse/0 구조로 맞춰줌
    if not final_sparse_zero.exists():
        cameras_bin = final_sparse_dir / "cameras.bin"
        images_bin = final_sparse_dir / "images.bin"
        points3d_bin = final_sparse_dir / "points3D.bin"

        if cameras_bin.exists() and images_bin.exists() and points3d_bin.exists():
            final_sparse_zero.mkdir(parents=True, exist_ok=True)

            shutil.copy2(cameras_bin, final_sparse_zero / "cameras.bin")
            shutil.copy2(images_bin, final_sparse_zero / "images.bin")
            shutil.copy2(points3d_bin, final_sparse_zero / "points3D.bin")

            for extra_name in ["frames.bin", "rigs.bin"]:
                extra_file = final_sparse_dir / extra_name
                if extra_file.exists():
                    shutil.copy2(extra_file, final_sparse_zero / extra_name)
        else:
            raise RuntimeError("최종 sparse 결과가 없습니다. image_undistorter 결과 확인 필요")

    if not (final_sparse_zero / "cameras.bin").exists():
        raise RuntimeError("sparse/0/cameras.bin 이 없습니다.")
    if not (final_sparse_zero / "images.bin").exists():
        raise RuntimeError("sparse/0/images.bin 이 없습니다.")
    if not (final_sparse_zero / "points3D.bin").exists():
        raise RuntimeError("sparse/0/points3D.bin 이 없습니다.")

def run_gaussian_training(scene_dir: Path, model_dir: Path):
    """
    Gaussian Splatting train.py 실행
    """
    model_dir.mkdir(parents=True, exist_ok=True)

    run_command([
        GAUSSIAN_PYTHON,
        GAUSSIAN_TRAIN,
        "-s", str(scene_dir),
        "-m", str(model_dir),
        "--iterations", str(TRAIN_ITERATIONS)
    ])


def run_pipeline(job_root: Path):
    """
    전체 자동 파이프라인

    job_root/
    ├─ upload/         # 업로드된 원본 영상
    ├─ frames/         # ffmpeg 추출 프레임
    ├─ scene/
    │  ├─ input/       # COLMAP 입력 이미지
    │  ├─ images/      # undistort 후 학습용 이미지
    │  ├─ sparse/0/    # COLMAP 결과
    │  └─ model/       # Gaussian 결과
    └─ status.json
    """
    job_id = job_root.name

    upload_dir = job_root / "upload"
    frames_dir = job_root / "frames"
    scene_dir = job_root / "scene"
    scene_input_dir = scene_dir / "input"
    model_dir = scene_dir / "model"

    try:
        # 업로드 영상 찾기
        video_files = list(upload_dir.glob("*"))
        if not video_files:
            raise RuntimeError("upload 폴더에 업로드된 영상 파일이 없습니다.")

        video_path = video_files[0]

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "extracting",
            "message": "ffmpeg로 프레임 추출 중"
        })

        run_ffmpeg(video_path, frames_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "preparing_scene",
            "message": "scene/input 준비 중"
        })

        prepare_scene_input(frames_dir, scene_input_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "colmap",
            "message": "COLMAP 실행 중"
        })

        run_colmap(scene_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "training",
            "message": "Gaussian Splatting 학습 중"
        })

        run_gaussian_training(scene_dir, model_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "done",
            "stage": "finished",
            "message": "전체 파이프라인 완료",
            "scene_dir": str(scene_dir),
            "model_dir": str(model_dir)
        })

    except subprocess.CalledProcessError as e:
        save_status(job_root, {
            "job_id": job_id,
            "status": "failed",
            "stage": "error",
            "message": "외부 명령 실행 실패",
            "error": str(e),
            "stdout": e.stdout[-2000:] if e.stdout else "",
            "stderr": e.stderr[-2000:] if e.stderr else ""
        })

    except Exception as e:
        save_status(job_root, {
            "job_id": job_id,
            "status": "failed",
            "stage": "error",
            "message": "파이프라인 실패",
            "error": str(e)
        })