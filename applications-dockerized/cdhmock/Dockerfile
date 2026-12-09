# DOCKERFILE OF CDH MOCK
# TEMPORARY stand-in for the real CDH, only for testing on the regular cluster.
# Two stages: stage 1 installs the packages using the mirror (URL and token live only here),
# stage 2 is the final image and copies only the installed packages.
# NEW: kbs-client is included, so cdhmock can fetch the secret from Trustee.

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
    MOCK_PORT=8006

WORKDIR /app

COPY --from=builder /deps /deps
COPY cdhmock.py .

# NEW: the Trustee client. cdhmock.py looks for ./kbs-client, which is /app/kbs-client here
COPY kbs-client .

# NEW: make sure kbs-client can be run (needs root, so switch user just for this line)
USER root
RUN chmod 755 /app/kbs-client

EXPOSE 8006

USER 1001

CMD ["python", "cdhmock.py"]