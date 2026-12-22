#!/usr/bin/env bash

set -e

BUCKET="de-c1w4-data-lake"
TRAINING_PATH="s3://$BUCKET/ratings_ml_training/"

echo "========================================"
echo "Starting DE-C1W4 Recommendation Pipeline"
echo "========================================"

echo ""
echo "[1/7] Starting Docker containers..."
docker compose up -d

echo ""
echo "[1/7] Docker containers started."

echo ""
echo "Current container status:"
docker compose ps

echo ""
echo "[2/7] Waiting for MySQL..."

until docker compose exec -T mysql mysqladmin ping -h localhost -uroot -proot --silent >/dev/null 2>&1; do
    echo "  MySQL is not ready yet..."
    sleep 2
done

echo "  MySQL is ready."

echo ""
echo "[3/7] Waiting for PostgreSQL..."

until docker compose exec -T postgres pg_isready -U postgres -d recommendation_db >/dev/null 2>&1; do
    echo "  PostgreSQL is not ready yet..."
    sleep 2
done

echo "  PostgreSQL is ready."

echo ""
echo "[4/7] Waiting for LocalStack..."

until docker compose exec -T localstack awslocal sts get-caller-identity >/dev/null 2>&1; do
    echo "  LocalStack is not ready yet..."
    sleep 2
done

echo "  LocalStack is ready."

echo ""
echo "[5/7] Checking S3 bucket..."

if docker compose exec -T localstack awslocal s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; then
    echo "  S3 bucket already exists: $BUCKET"
else
    echo "  S3 bucket does not exist."
    echo "  Creating S3 bucket: $BUCKET"

    docker compose exec -T localstack awslocal s3 mb "s3://$BUCKET"

    echo "  S3 bucket created."
fi

echo ""
echo "[6/7] Rebuilding training Parquet data..."
echo "  Existing training data will be replaced."

MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/transform_ratings_into_training_data.py

echo ""
echo "  Training ETL completed."

echo ""
echo "[7/7] Verifying training data..."

docker compose exec -T localstack \
    awslocal s3 ls "$TRAINING_PATH" --recursive

echo ""
echo "========================================"
echo "Pipeline is ready"
echo "========================================"

echo ""
echo "Containers:"
docker compose ps

echo ""
echo "Jupyter:"
echo "http://localhost:8888"

echo ""
echo "Training data has been rebuilt successfully."
echo ""