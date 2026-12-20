# orch-py:cpu: the only image orchestrate experiments run in (via run.sh, no network).
# Build: docker build -t orch-py:cpu ~/.claude/skills/orchestrate/docker
# A new package means: add it to requirements.txt (pinned) and rebuild. Agents never edit this.
FROM python:3.12-slim
RUN apt-get update \
 && apt-get install -y --no-install-recommends poppler-utils \
 && rm -rf /var/lib/apt/lists/*
COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt && rm /tmp/requirements.txt
# Runs as the host user with a read-only root: keep every cache in the /tmp tmpfs.
ENV HOME=/tmp MPLBACKEND=Agg MPLCONFIGDIR=/tmp/mpl PYTHONDONTWRITEBYTECODE=1
WORKDIR /work
