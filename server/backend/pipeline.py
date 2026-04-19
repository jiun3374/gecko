from pathlib import Path
import subprocess
import shutil

from backend.job_store import save_status

# ============================================================
# 외부 프로그램 / 실행 옵션 설정
# - ffmpeg: 영상에서 프레임 단위로 이미지 추출
# - COLMAP: 이미지 기반 3D 재구성
# - Gaussian Splatting: COLMAP의 결과물로 최종 학습
#
# 최종 구조 예시:
# storage/job(uuid)/
# ├─ upload/         : 업로드된 원본 영상
# ├─ frames/         : ffmpeg 추출 프레임
# ├─ scene/
# │  ├─ input/       : COLMAP 입력 이미지
# │  ├─ images/      : undistort 후 학습용 이미지
# │  ├─ sparse/0/    : COLMAP 결과
# │  └─ model/       : Gaussian 학습 결과
# └─ status.json     : 현재 상태를 저장
# ============================================================

FFMPEG_CMD = r"C:\Users\Hogang\Desktop\gs_work\tools\ffmpeg\bin\ffmpeg.exe"
COLMAP_CMD = r"C:\Users\Hogang\Desktop\gs_work\tools\Colmap\colmap-x64-windows-cuda\bin\colmap.exe"
GAUSSIAN_PYTHON = r"C:\Users\Hogang\anaconda3\envs\gaussian_splatting\python.exe"
GAUSSIAN_TRAIN = r"C:\Users\Hogang\Desktop\gs_work\tools\gaussian-splatting\train.py"

FRAME_FPS = 6 
TRAIN_ITERATIONS = 7000

# ============================================================
# 공통 실행 함수
# - ffmpeg, COLMAP, train.py 같은 외부 명령을 한곳에서 실행
# - 실패 시 예외를 발생
# ============================================================
def run_command(cmd, cwd=None):
    result = subprocess.run(
        cmd,
        cwd=cwd,
        capture_output=True,
        text=True,
        check=True
    )
    return result

# ============================================================
# 1) 영상 -> 프레임 이미지 추출
# - 업로드된 영상 파일을 ffmpeg로 잘라서 frames 폴더에 저장
# - COLMAP에 사용할 이미지의 원본
# ============================================================
def run_ffmpeg(video_path: Path, frames_dir: Path):
    frames_dir.mkdir(parents=True, exist_ok=True)

    cmd = [
        FFMPEG_CMD,
        "-i", str(video_path),
        "-vf", f"fps={FRAME_FPS}",
        str(frames_dir / "image_%03d.jpg")
    ]

    run_command(cmd)

# ============================================================
# 2) COLMAP 입력용 폴더 준비
# - ffmpeg로 추출한 프레임을 scene/input 으로 복사
# - 이후 COLMAP은 scene/input 안의 이미지들을 기준으로 동작
# ============================================================
def prepare_scene_input(frames_dir: Path, scene_input_dir: Path):
    scene_input_dir.mkdir(parents=True, exist_ok=True)

    image_files = list(frames_dir.glob("*.jpg")) + list(frames_dir.glob("*.png"))
    if not image_files:
        raise RuntimeError("frames 폴더에 이미지가 없습니다. ffmpeg 추출 실패 가능성 있음.")

    for image_path in image_files:
        shutil.copy2(image_path, scene_input_dir / image_path.name)

# ============================================================
# 3) COLMAP 재구성 실행
# - 최종적으로 Gaussian Splatting 학습이 읽을 수 있는 파일 생성
# ============================================================
def run_colmap(scene_dir: Path):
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

    # 특징점 추출: 각 이미지에서 시각적 특징 계산
    run_command([
        COLMAP_CMD,
        "feature_extractor",
        "--database_path", str(database_path),
        "--image_path", str(input_dir),
        "--ImageReader.single_camera", "1",
        "--FeatureExtraction.use_gpu", "1",
    ])

    # 이미지 간 특징점 매칭
    run_command([
        COLMAP_CMD,
        "exhaustive_matcher",
        "--database_path", str(database_path),
        "--FeatureMatching.use_gpu", "1",
    ])

    # sparse reconstruction 생성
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

    # 왜곡 보정 및 최종 학습용 구조 생성
    run_command([
        COLMAP_CMD,
        "image_undistorter",
        "--image_path", str(input_dir),
        "--input_path", str(mapper_result_dir),
        "--output_path", str(scene_dir),
        "--output_type", "COLMAP"
    ])

    # ========================================================
    # COLMAP 결과 검증 및 폴더 구조 보정
    # ========================================================
    final_images_dir = scene_dir / "images"
    final_sparse_dir = scene_dir / "sparse"
    final_sparse_zero = final_sparse_dir / "0"

    if not final_images_dir.exists():
        raise RuntimeError("최종 images 폴더가 없습니다. image_undistorter 결과 확인 필요")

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

    # 학습 시작 전 필수 파일 존재 여부 확인
    if not (final_sparse_zero / "cameras.bin").exists():
        raise RuntimeError("sparse/0/cameras.bin 이 없습니다.")
    if not (final_sparse_zero / "images.bin").exists():
        raise RuntimeError("sparse/0/images.bin 이 없습니다.")
    if not (final_sparse_zero / "points3D.bin").exists():
        raise RuntimeError("sparse/0/points3D.bin 이 없습니다.")


# ============================================================
# 4) Gaussian Splatting 학습 실행
# - COLMAP 결과를 바탕으로 train.py를 실행
# ============================================================
def run_gaussian_training(scene_dir: Path, model_dir: Path):
    model_dir.mkdir(parents=True, exist_ok=True)

    run_command([
        GAUSSIAN_PYTHON,
        GAUSSIAN_TRAIN,
        "-s", str(scene_dir),
        "-m", str(model_dir),
        "--iterations", str(TRAIN_ITERATIONS)
    ])


# ============================================================
# 전체 파이프라인 실행
# - 업로드 영상 확인
# - 프레임 추출
# - COLMAP 입력 준비
# - COLMAP 재구성
# - Gaussian Splatting 학습
# - 각 단계마다 status.json(현재 진행중인 상태) 갱신
# ============================================================
def run_pipeline(job_root: Path):
    job_id = job_root.name

    upload_dir = job_root / "upload"
    frames_dir = job_root / "frames"
    scene_dir = job_root / "scene"
    scene_input_dir = scene_dir / "input"
    model_dir = scene_dir / "model"

    try:
        # 업로드된 영상 1개를 기준으로 파이프라인 시작
        video_files = list(upload_dir.glob("*"))
        if not video_files:
            raise RuntimeError("upload 폴더에 업로드된 영상 파일이 없습니다.")

        video_path = video_files[0]

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "extracting",
            "progress": 0.1, 
            "message": "ffmpeg로 프레임 추출 중"
        })

        run_ffmpeg(video_path, frames_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "preparing_scene",
            "progress": 0.2,  
            "message": "scene/input 준비 중"
        })

        prepare_scene_input(frames_dir, scene_input_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "colmap",
            "progress": 0.4,
            "message": "COLMAP 실행 중"
        })

        run_colmap(scene_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "processing",
            "stage": "training",
            "progress": 0.7,  
            "message": "Gaussian Splatting 학습 중"
        })

        run_gaussian_training(scene_dir, model_dir)

        save_status(job_root, {
            "job_id": job_id,
            "status": "completed",
            "stage": "finished",
            "progress": 1.0,
            "message": "전체 파이프라인 완료",
            "scene_dir": str(scene_dir),
            "model_dir": str(model_dir)
        })

    # 외부 프로그램(ffmpeg / COLMAP / train.py) 실행 실패 처리
    except subprocess.CalledProcessError as e:
        save_status(job_root, {
            "job_id": job_id,
            "status": "failed",
            "stage": "error",
            "progress": 0.0, 
            "message": "외부 명령 실행 실패",
            "error": str(e),
            "stdout": e.stdout[-2000:] if e.stdout else "",
            "stderr": e.stderr[-2000:] if e.stderr else ""
        })

    # 그 외 파이프라인 내부 오류 처리
    except Exception as e:
        save_status(job_root, {
            "job_id": job_id,
            "status": "failed",
            "stage": "error",
            "progress": 0.0, 
            "message": "파이프라인 실패",
            "error": str(e)
        })