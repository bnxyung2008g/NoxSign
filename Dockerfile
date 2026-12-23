FROM python:3.12-slim

ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    PORT=8000

WORKDIR /app

RUN groupadd --system --gid 10001 noxsign \
    && useradd --system --uid 10001 --gid noxsign --create-home noxsign

COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY app.py signing.py gunicorn.conf.py Procfile ./
COPY static ./static

RUN mkdir -p /app/ota_store /app/zsign-bin && chown -R noxsign:noxsign /app
USER noxsign

EXPOSE 8000

HEALTHCHECK --interval=30s --timeout=5s --start-period=10s --retries=3 \
  CMD python -c "import os, urllib.request; urllib.request.urlopen('http://127.0.0.1:' + os.environ.get('PORT', '8000') + '/api/health', timeout=3)"

CMD ["gunicorn", "--config", "gunicorn.conf.py", "app:app"]
