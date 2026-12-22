# Roadtrip Guide voice server. Build and run:
#   docker build -t roadtrip-voice server && docker run -p 8080:8080 roadtrip-voice
FROM python:3.13-slim
RUN apt-get update && apt-get install -y --no-install-recommends ffmpeg curl && rm -rf /var/lib/apt/lists/*
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
# The Kokoro model (Apache 2.0), about 340 MB.
RUN mkdir models && \
    curl -fsSL -o models/kokoro-v1.0.onnx https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/kokoro-v1.0.onnx && \
    curl -fsSL -o models/voices-v1.0.bin https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.0/voices-v1.0.bin
COPY voice_server.py .
ENV PORT=8080 VOICE_CACHE=/app/cache
EXPOSE 8080
HEALTHCHECK CMD curl -fs http://localhost:8080/healthz || exit 1
CMD ["python", "voice_server.py"]
