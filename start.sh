#!/usr/bin/env bash

set -e

# ============================================================
# DE-C1W4 Recommendation Pipeline
#
# This script is designed to work for:
#   1. A fresh clone of the repository
#   2. A computer restart
#   3. Repeated project startup
#
# Terraform manages infrastructure.
# This script manages application/data bootstrap.
# ============================================================


# ============================================================
# Configuration
# ============================================================

BUCKET="de-c1w4-data-lake"
TRAINING_PATH="s3://$BUCKET/ratings_ml_training/"
EMBEDDINGS_PATH="s3://$BUCKET/embeddings/"

TERRAFORM_DIR="terraform"
LAMBDA_DIR="lambda"
LAMBDA_ZIP="$LAMBDA_DIR/recommendation_lambda.zip"

AWS_ENDPOINT="http://localhost:4566"


# ============================================================
# LocalStack credentials for AWS CLI
# ============================================================

export AWS_ACCESS_KEY_ID=test
export AWS_SECRET_ACCESS_KEY=test
export AWS_DEFAULT_REGION=us-east-1


# ============================================================
# Helper functions
# ============================================================

print_error() {
    echo ""
    echo "ERROR: $1"
    echo ""
}


print_step() {
    echo ""
    echo "========================================"
    echo "$1"
    echo "========================================"
}


command_exists() {
    command -v "$1" >/dev/null 2>&1
}


# ============================================================
# Project directory check
# ============================================================

if [ ! -f "docker-compose.yaml" ]; then
    print_error "docker-compose.yaml was not found.

Please run this script from the project root:

  ./start.sh

Current directory:
  $(pwd)"

    exit 1
fi


# ============================================================
# Dependency checks
# ============================================================

print_step "[1/15] Checking required dependencies"


MISSING_DEPENDENCIES=0


if ! command_exists docker; then
    echo "  ERROR: Docker was not found."
    echo "  Install Docker Desktop:"
    echo "  https://www.docker.com/products/docker-desktop/"
    MISSING_DEPENDENCIES=1
else
    echo "  OK: Docker found."
fi


if ! docker compose version >/dev/null 2>&1; then
    echo "  ERROR: Docker Compose was not available."
    echo "  Install/update Docker Desktop, which includes Docker Compose."
    echo "  https://www.docker.com/products/docker-desktop/"
    MISSING_DEPENDENCIES=1
else
    echo "  OK: Docker Compose found."
fi


if ! command_exists terraform; then
    echo "  ERROR: Terraform was not found."
    echo "  Install Terraform:"
    echo "  https://developer.hashicorp.com/terraform/install"
    MISSING_DEPENDENCIES=1
else
    echo "  OK: Terraform found."
fi


if ! command_exists aws; then
    echo "  ERROR: AWS CLI was not found."
    echo "  Install AWS CLI:"
    echo "  https://docs.aws.amazon.com/cli/latest/userguide/getting-started-install.html"
    MISSING_DEPENDENCIES=1
else
    echo "  OK: AWS CLI found."
fi


if [ "$MISSING_DEPENDENCIES" -ne 0 ]; then
    print_error "One or more required dependencies are missing.

Install the dependencies listed above and run:

  ./start.sh

again."

    exit 1
fi


# ============================================================
# Docker daemon check
# ============================================================

echo ""
echo "Checking whether Docker is running..."

if ! docker info >/dev/null 2>&1; then
    print_error "Docker is installed but the Docker daemon is not running.

Please:

  1. Start Docker Desktop.
  2. Wait until Docker Desktop reports that Docker is running.
  3. Run ./start.sh again."

    exit 1
fi

echo "  Docker daemon is running."


# ============================================================
# Start containers
# ============================================================

print_step "[2/15] Starting Docker containers"

if ! docker compose up -d; then
    print_error "Docker Compose failed to start the project.

Useful diagnostics:

  docker compose ps
  docker compose logs

Check the error above and the container logs for more information."

    exit 1
fi

echo ""
echo "Docker containers started."


echo ""
echo "Current container status:"
docker compose ps


# ============================================================
# Wait for MySQL
# ============================================================

print_step "[3/15] Waiting for MySQL"

until docker compose exec -T mysql mysqladmin ping -h localhost -uroot -proot --silent >/dev/null 2>&1; do
    echo "  MySQL is not ready yet..."
    sleep 2
done

echo "  MySQL is ready."


# ============================================================
# Wait for PostgreSQL
# ============================================================

print_step "[4/15] Waiting for PostgreSQL"

until docker compose exec -T postgres pg_isready -U postgres -d recommendation_db >/dev/null 2>&1; do
    echo "  PostgreSQL is not ready yet..."
    sleep 2
done

echo "  PostgreSQL is ready."


# ============================================================
# Wait for LocalStack
# ============================================================

print_step "[5/15] Waiting for LocalStack"

until docker compose exec -T localstack awslocal sts get-caller-identity >/dev/null 2>&1; do
    echo "  LocalStack is not ready yet..."
    sleep 2
done

echo "  LocalStack is ready."


# ============================================================
# Initialize Terraform
# ============================================================

print_step "[6/15] Initializing Terraform"

if ! terraform -chdir="$TERRAFORM_DIR" init; then
    print_error "Terraform initialization failed.

Check:

  terraform -chdir=terraform init

If the problem is related to the AWS provider, check your internet
connection and try again."

    exit 1
fi

echo ""
echo "  Terraform initialization completed."


# ============================================================
# Package Lambda
# ============================================================

print_step "[7/15] Packaging recommendation Lambda"

if [ ! -f "$LAMBDA_DIR/recommendation_lambda.py" ]; then
    print_error "Lambda source file was not found:

  $LAMBDA_DIR/recommendation_lambda.py

Make sure the repository was cloned completely."

    exit 1
fi


if [ ! -f "$LAMBDA_DIR/requirements.txt" ]; then
    print_error "Lambda requirements file was not found:

  $LAMBDA_DIR/requirements.txt

Make sure the repository was cloned completely."

    exit 1
fi


echo "  Building Lambda deployment package..."

if ! MSYS_NO_PATHCONV=1 docker run --rm \
    -v "$(pwd)/lambda:/lambda" \
    python:3.12-slim \
    bash -c "rm -rf /lambda/recommendation_package /lambda/recommendation_lambda.zip && pip install --no-cache-dir --target /lambda/recommendation_package -r /lambda/requirements.txt && cp /lambda/recommendation_lambda.py /lambda/recommendation_package/ && cd /lambda/recommendation_package && python -c \"import zipfile, os; z=zipfile.ZipFile('/lambda/recommendation_lambda.zip','w',zipfile.ZIP_DEFLATED); [z.write(os.path.join(root,f),os.path.relpath(os.path.join(root,f),'/lambda/recommendation_package')) for root,dirs,files in os.walk('.') for f in files]; z.close()\""; then

    print_error "Failed to build the Lambda deployment package.

Check:

  docker images

and make sure Docker can pull:

  python:3.12-slim

Also check the Lambda requirements file:

  lambda/requirements.txt"

    exit 1
fi


if [ ! -f "$LAMBDA_ZIP" ]; then
    print_error "Lambda packaging completed without creating:

  $LAMBDA_ZIP"

    exit 1
fi


echo "  Lambda package created:"
echo "  $LAMBDA_ZIP"


# ============================================================
# Terraform validation
# ============================================================

print_step "[8/15] Validating Terraform configuration"

if ! terraform -chdir="$TERRAFORM_DIR" fmt -check; then
    echo ""
    echo "  Terraform formatting needs attention."
    echo "  Run:"
    echo ""
    echo "    terraform -chdir=terraform fmt"
    echo ""
    echo "  Then run ./start.sh again."

    exit 1
fi


if ! terraform -chdir="$TERRAFORM_DIR" validate; then
    print_error "Terraform configuration is invalid.

Run:

  terraform -chdir=terraform validate

and fix the reported configuration errors."

    exit 1
fi

echo "  Terraform configuration is valid."


# ============================================================
# Terraform apply
# ============================================================

print_step "[9/15] Applying Terraform infrastructure"

echo "  Terraform will create or reconcile the local AWS infrastructure."
echo ""

if ! terraform -chdir="$TERRAFORM_DIR" apply -auto-approve; then
    print_error "Terraform failed to create or reconcile the infrastructure.

Useful diagnostics:

  terraform -chdir=terraform plan
  terraform -chdir=terraform state list

Also check LocalStack:

  docker compose ps
  docker compose logs localstack

The application/data bootstrap has been stopped because the required
infrastructure is not ready."

    exit 1
fi

echo ""
echo "  Terraform infrastructure is ready."


# ============================================================
# Verify Terraform-managed infrastructure
# ============================================================

print_step "[10/15] Verifying Terraform-managed infrastructure"


echo ""
echo "Terraform state:"
terraform -chdir="$TERRAFORM_DIR" state list


echo ""
echo "S3 bucket:"

if ! docker compose exec -T localstack \
    awslocal s3api head-bucket --bucket "$BUCKET" >/dev/null 2>&1; then

    print_error "Terraform completed successfully, but the S3 bucket was not found:

  $BUCKET

Check LocalStack and Terraform state."

    exit 1
fi

echo "  OK: $BUCKET"


echo ""
echo "Kinesis stream:"

if ! docker compose exec -T localstack \
    awslocal kinesis describe-stream-summary \
    --stream-name de-c1w4-recommendations >/dev/null 2>&1; then

    print_error "The Kinesis stream was not found:

  de-c1w4-recommendations

Check Terraform and LocalStack."

    exit 1
fi

echo "  OK: de-c1w4-recommendations"


echo ""
echo "Lambda function:"

if ! docker compose exec -T localstack \
    awslocal lambda get-function \
    --function-name de-c1w4-recommendation-lambda >/dev/null 2>&1; then

    print_error "The recommendation Lambda was not found.

Check:

  terraform -chdir=terraform state list
  docker compose logs localstack"

    exit 1
fi

echo "  OK: de-c1w4-recommendation-lambda"


echo ""
echo "Kinesis -> Lambda event source mapping:"

EVENT_MAPPING_STATE="$(
    docker compose exec -T localstack \
    awslocal lambda list-event-source-mappings \
    --function-name de-c1w4-recommendation-lambda \
    --query 'EventSourceMappings[0].State' \
    --output text
)"

if [ "$EVENT_MAPPING_STATE" != "Enabled" ]; then
    print_error "The Kinesis -> Lambda event source mapping is not enabled.

Current state:

  $EVENT_MAPPING_STATE

Check:

  docker compose exec -T localstack awslocal lambda list-event-source-mappings --function-name de-c1w4-recommendation-lambda"

    exit 1
fi

echo "  OK: Event source mapping is Enabled."


# ============================================================
# PostgreSQL / pgvector
# ============================================================

print_step "[11/15] Initializing PostgreSQL vector database"

if ! docker compose exec -T postgres \
    psql -U postgres -d recommendation_db \
    -c "CREATE EXTENSION IF NOT EXISTS vector; CREATE TABLE IF NOT EXISTS user_emb (id INT PRIMARY KEY, embedding VECTOR(32)); CREATE TABLE IF NOT EXISTS item_emb (id VARCHAR PRIMARY KEY, embedding VECTOR(32));"; then

    print_error "PostgreSQL vector database initialization failed.

Check:

  docker compose logs postgres

Make sure the PostgreSQL container is healthy."

    exit 1
fi

echo "  PostgreSQL vector database is ready."


# ============================================================
# Training ETL
# ============================================================

print_step "[12/15] Rebuilding training Parquet data"

echo "  Existing training data will be replaced."

if ! MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/transform_ratings_into_training_data.py; then

    print_error "Training ETL failed.

Check:

  docker compose logs jupyter

Also verify that MySQL contains the expected ClassicModels and ratings data."

    exit 1
fi

echo ""
echo "  Training ETL completed."


# ============================================================
# Generate embeddings
# ============================================================

echo ""
echo "Generating embeddings..."

if ! MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/generate_embeddings.py; then

    print_error "Embedding generation failed.

Check:

  docker compose logs jupyter

Also verify that the training Parquet data was created successfully."

    exit 1
fi

echo ""
echo "  Embedding generation completed."


# ============================================================
# Upload embeddings to S3
# ============================================================

echo ""
echo "Uploading embeddings to S3..."

echo ""
echo "  Uploading item embeddings..."

if ! aws --endpoint-url="$AWS_ENDPOINT" \
    s3 cp \
    notebooks/embeddings/item_embeddings.csv \
    "s3://$BUCKET/embeddings/item_embeddings.csv"; then

    print_error "Failed to upload item embeddings to LocalStack S3.

Check:

  aws --endpoint-url=http://localhost:4566 s3 ls

and:

  docker compose logs localstack"

    exit 1
fi

echo "  Item embeddings uploaded."


echo ""
echo "  Uploading user embeddings..."

if ! aws --endpoint-url="$AWS_ENDPOINT" \
    s3 cp \
    notebooks/embeddings/user_embeddings.csv \
    "s3://$BUCKET/embeddings/user_embeddings.csv"; then

    print_error "Failed to upload user embeddings to LocalStack S3."

    exit 1
fi

echo "  User embeddings uploaded."


# ============================================================
# Load embeddings into PostgreSQL
# ============================================================

echo ""
echo "Loading embeddings into PostgreSQL..."

if ! MSYS_NO_PATHCONV=1 docker compose exec -T jupyter \
    python /home/jovyan/jobs/load_embeddings_into_postgres.py; then

    print_error "PostgreSQL embedding ingestion failed.

Check:

  docker compose logs jupyter
  docker compose logs postgres"

    exit 1
fi

echo ""
echo "  PostgreSQL embedding ingestion completed."


# ============================================================
# Final verification
# ============================================================

print_step "[13/15] Verifying pipeline data"


echo ""
echo "Training data:"

if ! docker compose exec -T localstack \
    awslocal s3 ls "$TRAINING_PATH" --recursive; then

    print_error "Training data could not be listed from S3."

    exit 1
fi


echo ""
echo "Embeddings:"

if ! docker compose exec -T localstack \
    awslocal s3 ls "$EMBEDDINGS_PATH" --recursive; then

    print_error "Embedding files could not be listed from S3."

    exit 1
fi


echo ""
echo "PostgreSQL embedding counts:"

if ! docker compose exec -T postgres \
    psql -U postgres -d recommendation_db \
    -c "SELECT 'user_emb' AS table_name, COUNT(*) AS row_count, vector_dims((SELECT embedding FROM user_emb LIMIT 1)) AS vector_dimensions UNION ALL SELECT 'item_emb', COUNT(*), vector_dims((SELECT embedding FROM item_emb LIMIT 1)) FROM item_emb;"; then

    print_error "PostgreSQL embedding verification failed."

    exit 1
fi


# ============================================================
# Final infrastructure verification
# ============================================================

print_step "[14/15] Final infrastructure verification"


echo ""
echo "S3:"
docker compose exec -T localstack \
    awslocal s3 ls


echo ""
echo "Kinesis:"
docker compose exec -T localstack \
    awslocal kinesis describe-stream-summary \
    --stream-name de-c1w4-recommendations


echo ""
echo "Lambda:"
docker compose exec -T localstack \
    awslocal lambda get-function \
    --function-name de-c1w4-recommendation-lambda \
    --query 'Configuration.[FunctionName,State,LastUpdateStatus,Runtime,Handler]' \
    --output table


echo ""
echo "Kinesis -> Lambda:"
docker compose exec -T localstack \
    awslocal lambda list-event-source-mappings \
    --function-name de-c1w4-recommendation-lambda \
    --query 'EventSourceMappings[].{State:State,StartingPosition:StartingPosition,BatchSize:BatchSize}' \
    --output table


# ============================================================
# Final project status
# ============================================================

print_step "[15/15] Project startup completed"

echo ""
echo "========================================"
echo "Pipeline is ready"
echo "========================================"

echo ""
echo "Jupyter:"
echo "  http://localhost:8888"

echo ""
echo "S3 bucket:"
echo "  s3://$BUCKET"

echo ""
echo "Training data:"
echo "  s3://$BUCKET/ratings_ml_training/"

echo ""
echo "Embeddings:"
echo "  s3://$BUCKET/embeddings/"

echo ""
echo "Recommendation output:"
echo "  s3://$BUCKET/recommendations/"

echo ""
echo "PostgreSQL:"
echo "  recommendation_db"

echo ""
echo "Vector tables:"
echo "  user_emb"
echo "  item_emb"

echo ""
echo "Terraform-managed infrastructure:"
echo "  S3 bucket"
echo "  Kinesis stream"
echo "  IAM role"
echo "  IAM policy"
echo "  Lambda function"
echo "  Kinesis -> Lambda event source mapping"

echo ""
echo "The local DE-C1W4 environment has been"
echo "created/reconciled and is ready to use."
echo ""