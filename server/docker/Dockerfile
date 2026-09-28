# gs-pipeline: FFmpeg + COLMAP(CUDA) + gsplat 를 담은 단일 이미지
#
# 빌드: bash scripts/build_image.sh     (처음 1회 30~60분, COLMAP/gsplat CUDA 컴파일)
#
# Ubuntu apt 의 colmap 패키지는 CUDA 없이 빌드되어 GPU SIFT 를 쓸 수 없다.
# 그래서 COLMAP 을 CUDA 로 직접 빌드한다.

FROM nvidia/cuda:12.4.1-cudnn-devel-ubuntu22.04

ARG COLMAP_VERSION=3.11.1
ARG GSPLAT_REF=04b7d5b
# RTX 4070 Ti = 8.9 (Ada). 다른 GPU면 build_image.sh 의 CUDA_ARCH 를 바꾼다 (예: 3090 = 8.6)
ARG CUDA_ARCH=8.9
ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
        git cmake ninja-build build-essential ca-certificates ffmpeg \
        python3 python3-venv python3-dev \
        libboost-program-options-dev libboost-filesystem-dev libboost-graph-dev libboost-system-dev \
        libeigen3-dev libflann-dev libfreeimage-dev libmetis-dev libgoogle-glog-dev libgflags-dev \
        libgtest-dev libgmock-dev libsqlite3-dev libglew-dev qtbase5-dev libqt5opengl5-dev \
        libcgal-dev libceres-dev libcurl4-openssl-dev libssl-dev \
        libglib2.0-0 libgl1 libgomp1 \
    && rm -rf /var/lib/apt/lists/*

# ---------------------------------------------------------------- COLMAP (CUDA)
RUN git clone --depth 1 --branch ${COLMAP_VERSION} https://github.com/colmap/colmap.git /src/colmap \
    && cmake -S /src/colmap -B /src/colmap/build -GNinja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_CUDA_ARCHITECTURES=$(echo ${CUDA_ARCH} | tr -d .) \
        -DCUDA_ENABLED=ON \
        -DGUI_ENABLED=OFF \
        -DTESTS_ENABLED=OFF \
        -DCMAKE_INSTALL_PREFIX=/opt/colmap \
    && cmake --build /src/colmap/build --target install \
    && rm -rf /src/colmap
ENV PATH=/opt/colmap/bin:$PATH \
    QT_QPA_PLATFORM=offscreen

# ---------------------------------------------------------------- PyTorch + gsplat
RUN python3 -m venv /opt/venv
ENV PATH=/opt/venv/bin:$PATH \
    CUDA_HOME=/usr/local/cuda \
    TORCH_CUDA_ARCH_LIST=${CUDA_ARCH} \
    FORCE_CUDA=1 \
    MAX_JOBS=8

RUN pip install --no-cache-dir --upgrade pip setuptools wheel \
    && pip install --no-cache-dir \
        torch==2.6.0+cu124 torchvision==0.21.0+cu124 \
        --index-url https://download.pytorch.org/whl/cu124

# 커밋 고정 (v1.5.3 이후, 2026-04). simple_trainer 옵션 이름이 버전마다 바뀌므로 올릴 때 pipeline/trainers/gsplat.py 도 확인
RUN git clone https://github.com/nerfstudio-project/gsplat.git /opt/gsplat \
    && cd /opt/gsplat && git checkout ${GSPLAT_REF} && git submodule update --init --recursive \
    && pip install --no-cache-dir --no-build-isolation -e .

# simple_trainer 가 실제로 import 하는 것 + 파이프라인 의존성
RUN pip install --no-cache-dir \
        "numpy<2" "opencv-python-headless<4.11" "imageio[ffmpeg]" tqdm "tyro>=0.8.8" viser \
        scipy scikit-learn "torchmetrics[image]" Pillow pillow-heif piexif tensorboard pyyaml \
        matplotlib splines plyfile \
    && pip install --no-cache-dir --no-build-isolation \
        "git+https://github.com/rmbrualla/pycolmap@cc7ea4b7301720ac29287dbe450952511b32125e" \
        "git+https://github.com/nerfstudio-project/nerfview@4538024fe0d15fd1a0e4d760f3695fc44ca72787" \
        "git+https://github.com/rahul-goel/fused-ssim@328dc9836f513d00c4b5bc38fe30478b4435cbb5"

# LPIPS 가중치를 이미지에 미리 받아둔다 (simple_trainer 가 시작할 때마다 다운로드하지 않도록)
ENV TORCH_HOME=/opt/torch_cache \
    GSPLAT_EXAMPLES=/opt/gsplat/examples
RUN python -c "from torchmetrics.image.lpip import LearnedPerceptualImagePatchSimilarity as L; L(net_type='alex'); L(net_type='vgg')" \
    && chmod -R a+rwX /opt/torch_cache

# 빌드 확인 (CUDA 가 빠진 COLMAP 이면 여기서 실패)
RUN colmap -h | grep -q "with CUDA" \
    && ffmpeg -version > /dev/null \
    && python -c "import gsplat, cv2, plyfile, pycolmap, fused_ssim, pillow_heif; print('ok')"

# ---------------------------------------------------------------- GLOMAP (전역 SfM mapper)
# COLMAP mapper(점진적 방식) 대신 카메라 위치 계산만 담당한다. 특징점 추출/매칭은 위 COLMAP 을 그대로 쓴다.
# 앞 단계 캐시를 살리려고 맨 뒤에 둔다. GLOMAP 은 자기 버전에 맞는 COLMAP/PoseLib 를 직접 받아 정적 링크한다.
# GLOMAP 은 CMake 3.28+ 가 필요한데 Ubuntu 22.04 기본은 3.22 -> pip 로 받은 cmake 를 이 단계에서만 쓴다
ARG GLOMAP_VERSION=1.0.0
RUN pip install --no-cache-dir "cmake>=3.28,<4" \
    && git clone --depth 1 --branch ${GLOMAP_VERSION} https://github.com/colmap/glomap.git /src/glomap \
    && cmake -S /src/glomap -B /src/glomap/build -GNinja \
        -DCMAKE_BUILD_TYPE=Release \
        -DCMAKE_CUDA_ARCHITECTURES=$(echo ${CUDA_ARCH} | tr -d .) \
        -DCMAKE_INSTALL_PREFIX=/opt/glomap \
    && cmake --build /src/glomap/build --target install \
    && rm -rf /src/glomap \
    && /opt/glomap/bin/glomap -h > /dev/null
ENV PATH=/opt/glomap/bin:$PATH

# ---------------------------------------------------------------- 품질/속도 옵션 (맨 뒤: 앞 단계 캐시 유지)
# tensorly: gsplat 밝기 보정(post_processing=bilateral_grid, lib_bilagrid) 의존성
# vocab tree: 사진이 많을 때 모든 쌍 대신 비슷한 사진끼리만 매칭 (COLMAP 3.11 공식 릴리스 파일)
RUN pip install --no-cache-dir tensorly \
    && mkdir -p /opt/colmap/share \
    && python -c "import urllib.request as u; u.urlretrieve('https://github.com/colmap/colmap/releases/download/3.11.1/vocab_tree_flickr100K_words32K.bin', '/opt/colmap/share/vocab_tree_flickr100K_words32K.bin')" \
    && test $(stat -c %s /opt/colmap/share/vocab_tree_flickr100K_words32K.bin) -eq 15229678 \
    && python -c "import tensorly, sys; sys.path.insert(0, '/opt/gsplat/examples'); import lib_bilagrid; print('bilagrid ok')"
ENV VOCAB_TREE_PATH=/opt/colmap/share/vocab_tree_flickr100K_words32K.bin

# 파이프라인 코드는 실행 시 -v 로 /opt/gs_docker 에 마운트한다 (코드 수정 시 재빌드 불필요)
ENV PYTHONPATH=/opt/gs_docker \
    PYTHONUNBUFFERED=1 \
    HOME=/tmp \
    MPLCONFIGDIR=/tmp/matplotlib
WORKDIR /workspace
