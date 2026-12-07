# DOCKERFILE OF CONF APP
# App 1: for now deployed as a normal pod (later as a CVM peer pod).
# Two stages: stage 1 installs the packages using the mirror (URL and token live only here),
# stage 2 is the final image and copies only the installed packages.

# ---------- stage 1: install packages ----------
FROM <artifactory_url>/ibm9/python-311:1-52.xxxxx AS builder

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
FROM <artifactory_url>/ibm9/python-311:1-52.xxxxx

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PYTHONPATH=/deps \
    PORT=8080

WORKDIR /app

COPY --from=builder /deps /deps
COPY confapp.py .

EXPOSE 8080

USER 1001

CMD ["python", "confapp.py"]