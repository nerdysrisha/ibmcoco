# DOCKERFILE OF FRONTEND
# App 2: normal worker pod (web frontend).
# Two stages: stage 1 installs the packages using the mirror (URL and token live only here),
# stage 2 is the final image and copies only the installed packages, so no URL or token is in its history.

# ---------- stage 1: install packages ----------
FROM <artifactory_url>/ibm9/python-311:1-52.171xxx AS builder

# Build-time proxy / package index settings (they stay in this stage only, not in the final image)
ARG HTTP_PROXY
ARG HTTPS_PROXY
ARG PIP_INDEX_URL
ARG PIP_TRUSTED_HOST

ENV PIP_DISABLE_PIP_VERSION_CHECK=1

WORKDIR /build
COPY requirements.txt .
USER root
RUN mkdir -p /deps && \
    if [ -n "$HTTP_PROXY" ]; then \
        pip install --proxy "$HTTP_PROXY" --no-cache-dir --target /deps -r requirements.txt; \
    else \
        pip install --no-cache-dir --target /deps -r requirements.txt; \
    fi
# ---------- stage 2: final image ----------
FROM <artifactory_url>/ibm9/python-311:1-52.171xxx

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONPATH=/deps \
    PORT=8080

WORKDIR /app

# only the installed packages come across, nothing about the mirror
COPY --from=builder /deps /deps

COPY frontend.py .
COPY templates ./templates

EXPOSE 8080

# Numeric non-root user: OpenShift's restricted SCC replaces the UID, and the files
# above are readable by any UID. Change 1001 if your base image uses another user.
USER 1001

CMD ["python", "frontend.py"]