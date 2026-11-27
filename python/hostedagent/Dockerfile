# Only needed for Lab 7 (container-image path). Labs 1-2 use code deploy: no Dockerfile required.
FROM python:3.13-slim

# Python agents fail to start without this.
ENV PYTHONNOUSERSITE=1

WORKDIR /app
COPY requirements.txt ./
RUN pip install --no-cache-dir -r requirements.txt

COPY . .

# Precompile bytecode so cold starts don't pay for it.
RUN python -m compileall -q . || true

EXPOSE 8088
CMD ["python", "main.py"]
