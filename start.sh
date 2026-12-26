#!/usr/bin/env bash

set -e

BUCKET="de-c1w4-data-lake"
TRAINING_PATH="s3://$BUCKET/ratings_ml_training/"
EMBEDDINGS_PATH="s3://$BUCKET/embeddings/"

# LocalStack credentials for the host AWS CLI
export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1

echo "========================================"
echo "Starting DE-C1W4 Recommendation Pipeline"
echo "========================================"

echo ""
echo "[1/11] Starting Docker containers..."
docker compose up -d

echo ""
echo "[1/11] Docker containers started."

echo ""
echo "Current container status:"
docker compose ps


echo ""
echo "[2/11] Waiting for MySQL..."

until docker compose exec -T mysql mysqladmin ping -h localhost -uroot -proot --silent >/dev/null 2>&1; do
    echo "  MySQL is not ready yet..."
    sleep 2
done

echo "  MySQL is ready."


echo ""
echo "[3/11] Waiting for PostgreSQL..."

until docker compose exec -T postgres pg_isready -U postgres -d recommendation_db >/dev/null 2>&1; do
    echo "  PostgreSQL is not ready yet..."
    sleep 2
done

echo "  PostgreSQL is ready."


echo ""
echo "[4/11] Waiting for LocalStack..."

until docker compose exec -T localstack awslocal sts get-caller-identity >/dev/null 2>&1; do
    echo "  LocalStack is not ready yet..."
    sleep 2
done

echo "  LocalStack is ready."


echo ""
echo "[5/11] Checking S3 bucket..."

if docker compose exec -T localstack awslocal s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; then
    echo "  S3 bucket already exists: $BUCKET"
else
    echo "  S3 bucket does not exist."
    echo "  Creating S3 bucket: $BUCKET"

    docker compose exec -T localstack awslocal s3 mb "s3://$BUCKET"

    echo "  S3 bucket created."
fi


echo ""
echo "[6/11] Initializing PostgreSQL vector database..."

docker compose exec -T postgres \
    psql -U postgres -d recommendation_db \
    -c "CREATE EXTENSION IF NOT EXISTS vector; CREATE TABLE IF NOT EXISTS user_emb (id INT PRIMARY KEY, embedding VECTOR(32)); CREATE TABLE IF NOT EXISTS item_emb (id VARCHAR PRIMARY KEY, embedding VECTOR(32));"

echo "  PostgreSQL vector database is ready."


echo ""
echo "[7/11] Rebuilding training Parquet data..."
echo "  Existing training data will be replaced."

MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/transform_ratings_into_training_data.py

echo ""
echo "  Training ETL completed."


echo ""
echo "[8/11] Generating embeddings..."
echo "  Existing embedding CSV files will be replaced."

MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/generate_embeddings.py

echo ""
echo "  Embedding generation completed."


echo ""
echo "[9/11] Uploading embeddings to S3..."

echo "  Uploading item embeddings..."

aws --endpoint-url=http://localhost:4566 \
    s3 cp \
    notebooks/embeddings/item_embeddings.csv \
    "s3://$BUCKET/embeddings/item_embeddings.csv"

echo "  Item embeddings uploaded."

echo ""
echo "  Uploading user embeddings..."

aws --endpoint-url=http://localhost:4566 \
    s3 cp \
    notebooks/embeddings/user_embeddings.csv \
    "s3://$BUCKET/embeddings/user_embeddings.csv"

echo "  User embeddings uploaded."


echo ""
echo "[10/11] Loading embeddings into PostgreSQL..."

MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/load_embeddings_into_postgres.py

echo ""
echo "  PostgreSQL embedding ingestion completed."


echo ""
echo "[11/11] Verifying pipeline data..."

echo ""
echo "  Training data:"
docker compose exec -T localstack \
    awslocal s3 ls "$TRAINING_PATH" --recursive

echo ""
echo "  Embeddings:"
docker compose exec -T localstack \
    awslocal s3 ls "$EMBEDDINGS_PATH" --recursive

echo ""
echo "  PostgreSQL embedding counts:"

docker compose exec -T postgres \
    psql -U postgres -d recommendation_db \
    -c "SELECT 'user_emb' AS table_name, COUNT(*) AS row_count, vector_dims((SELECT embedding FROM user_emb LIMIT 1)) AS vector_dimensions UNION ALL SELECT 'item_emb', COUNT(*), vector_dims((SELECT embedding FROM item_emb LIMIT 1)) AS vector_dimensions FROM item_emb;"
    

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
echo "S3 bucket:"
echo "s3://$BUCKET"

echo ""
echo "Training data:"
echo "s3://$BUCKET/ratings_ml_training/"

echo ""
echo "Embeddings:"
echo "s3://$BUCKET/embeddings/"

echo ""
echo "PostgreSQL:"
echo "recommendation_db"

echo ""
echo "Vector tables:"
echo "  user_emb"
echo "  item_emb"

echo ""
echo "Training data, embeddings, and PostgreSQL vector data have been rebuilt successfully."
echo ""