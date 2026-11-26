# Image API toko (Python slim, non-root). Dibangun dari folder toko-umkm (context ..), kode app/ tidak diubah.
FROM python:3.12-slim
WORKDIR /app
COPY app/api.py app/generate_data.py ./
ENV PYTHONUNBUFFERED=1 TOKO_DB=/data/toko.db TOKO_HOST=0.0.0.0 TOKO_PORT=5000 TOKO_DELAY_MS=20
EXPOSE 5000
USER 10001:10001
CMD ["python3", "api.py"]
