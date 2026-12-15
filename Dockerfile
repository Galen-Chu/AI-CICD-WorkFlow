FROM python:3.15-slim

WORKDIR /app

COPY requirements.txt .
# The base image ships an older setuptools with a known HIGH CVE — raise it
# past the fixed version before installing anything. The Trivy gate in
# ci-cd.yml fails the build if this ever regresses.
RUN pip install --no-cache-dir "setuptools>=78.1.1" \
    && pip install --no-cache-dir -r requirements.txt

COPY src/ src/

EXPOSE 8000

CMD ["gunicorn", "--bind", "0.0.0.0:8000", "src.app:app"]
