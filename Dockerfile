# Evaluation image: loads the saved models and scores them on the held-out test blocks. Kind: batch.
# Built to the course submission rules: CPU only, no network, read-only root filesystem, non-root user,
# input from /data (may be empty), output to /out, no arguments needed, no training at run time.
FROM python:3.11-slim

WORKDIR /app

# Slow or flaky networks: generous pip timeouts, and the big torch wheel in its own cached layer so a
# failure in the smaller packages afterwards does not download it again. Build-time only (ARG).
ARG PIP_DEFAULT_TIMEOUT=300
ARG PIP_RETRIES=15
COPY requirements-docker.txt .
RUN pip install --no-cache-dir --no-deps "torch==2.11.0+cpu" \
        --extra-index-url https://download.pytorch.org/whl/cpu
# Everything pinned in requirements-docker.txt (torch is already satisfied by the layer above).
RUN pip install --no-cache-dir -r requirements-docker.txt \
        --extra-index-url https://download.pytorch.org/whl/cpu

# Code, trained weights and the baked-in study-area data all live under /app (never under /tmp).
COPY src/ /app/src/
COPY scripts/ /app/scripts/
COPY tests/ /app/tests/
COPY models/ /app/models/
COPY assets/ /app/assets/
COPY docs/ /app/docs/
COPY README.md RL-project.geojson /app/

# The root filesystem is read-only at run time: send every cache to /tmp.
ENV HOME=/tmp \
    MPLCONFIGDIR=/tmp/mpl \
    XDG_CACHE_HOME=/tmp/cache \
    TORCH_HOME=/tmp/torch \
    NUMBA_CACHE_DIR=/tmp/numba \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    OMP_NUM_THREADS=4 \
    MKL_NUM_THREADS=4

RUN useradd -m -u 10001 runner
USER runner

ENTRYPOINT ["python", "/app/src/run.py", "--data", "/data", "--out", "/out"]
