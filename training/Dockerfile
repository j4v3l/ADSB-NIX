FROM python:3.11.13-slim-bookworm@sha256:86adf8dbadc3d6e82ee5dd2c74bec2e1c2467cdad47886280501df722372d2e1
ENV PYTHONUNBUFFERED=1 TOKENIZERS_PARALLELISM=false HF_HOME=/work/cache
RUN apt-get update && apt-get install -y --no-install-recommends ca-certificates libgomp1 && rm -rf /var/lib/apt/lists/*
COPY training/requirements.txt /opt/training-requirements.txt
RUN pip install --no-cache-dir -r /opt/training-requirements.txt && pip check
# Triton/bitsandbytes compile a small CUDA launcher during the readiness probe.
RUN apt-get update && apt-get install -y --no-install-recommends gcc libc6-dev && rm -rf /var/lib/apt/lists/*
ENV HF_HUB_DISABLE_XET=1 HF_HUB_DOWNLOAD_TIMEOUT=30
WORKDIR /app
COPY ml/*.py /app/ml/
COPY training/*.py /app/training/
ENTRYPOINT ["python", "/app/training/train.py"]
