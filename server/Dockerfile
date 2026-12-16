FROM python:3.12-slim

WORKDIR /app
COPY ezcode_server.py .

ENV EZCODE_DATA_DIR=/data \
    EZCODE_SERVER_HOST=0.0.0.0 \
    EZCODE_SERVER_PORT=8080

VOLUME ["/data"]
EXPOSE 8080

CMD ["python3", "ezcode_server.py"]
