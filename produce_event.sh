#!/usr/bin/env bash

set -e

# ============================================================
# DE-C1W4 Recommendation Pipeline
#
# Sends one test event through:
#
#   Kinesis
#      ↓
#   Lambda
#      ↓
#   PostgreSQL / pgvector
#      ↓
#   S3 recommendation output
#
# The script waits for Lambda to process the event and then
# displays the generated recommendation JSON.
#
# Usage:
#
#   ./produce_event.sh
# ============================================================

STREAM_NAME="de-c1w4-recommendations"
LAMBDA_NAME="de-c1w4-recommendation-lambda"
S3_BUCKET="de-c1w4-data-lake"
S3_PREFIX="recommendations/"
NETWORK_NAME="m1w4-recommendation-pipeline_de-network"

MAX_WAIT_SECONDS=30
POLL_INTERVAL=2

print_error() {
    echo ""
    echo "ERROR: $1"
    echo ""
}

# ------------------------------------------------------------
# Check Docker
# ------------------------------------------------------------

echo ""
echo "========================================"
echo "DE-C1W4 Streaming Recommendation Demo"
echo "========================================"
echo ""

if ! command -v docker >/dev/null 2>&1; then
    print_error "Docker was not found.

Please install Docker Desktop and make sure it is running."
    exit 1
fi

if ! docker info >/dev/null 2>&1; then
    print_error "Docker is installed but the Docker daemon is not running.

Please start Docker Desktop and try again."
    exit 1
fi

# ------------------------------------------------------------
# Check project root
# ------------------------------------------------------------

if [ ! -f "docker-compose.yaml" ]; then
    print_error "docker-compose.yaml was not found.

Please run this script from the project root."
    exit 1
fi

# ------------------------------------------------------------
# Check LocalStack
# ------------------------------------------------------------

echo "Checking LocalStack..."

if ! docker compose ps --status running localstack >/dev/null 2>&1; then
    print_error "The LocalStack container is not running.

Start the project first:

  ./start.sh"
    exit 1
fi

echo "  LocalStack is running."

# ------------------------------------------------------------
# Check Kinesis stream
# ------------------------------------------------------------

echo ""
echo "Checking Kinesis stream..."

if ! docker compose exec -T localstack \
    awslocal kinesis describe-stream-summary \
    --stream-name "$STREAM_NAME" >/dev/null 2>&1; then

    print_error "Kinesis stream was not found:

  $STREAM_NAME

Run:

  ./start.sh"
    exit 1
fi

echo "  Kinesis stream is available."

# ------------------------------------------------------------
# Check Lambda
# ------------------------------------------------------------

echo ""
echo "Checking recommendation Lambda..."

if ! docker compose exec -T localstack \
    awslocal lambda get-function \
    --function-name "$LAMBDA_NAME" >/dev/null 2>&1; then

    print_error "The recommendation Lambda was not found.

Run:

  ./start.sh"
    exit 1
fi

echo "  Recommendation Lambda is available."

# ------------------------------------------------------------
# Check event source mapping
# ------------------------------------------------------------

echo ""
echo "Checking Kinesis -> Lambda event source mapping..."

EVENT_MAPPING_STATE="$(
    docker compose exec -T localstack \
    awslocal lambda list-event-source-mappings \
    --function-name "$LAMBDA_NAME" \
    --query 'EventSourceMappings[0].State' \
    --output text
)"

if [ "$EVENT_MAPPING_STATE" != "Enabled" ]; then
    print_error "The Kinesis -> Lambda event source mapping is not enabled.

Current state:

  $EVENT_MAPPING_STATE

Run:

  ./start.sh"
    exit 1
fi

echo "  Event source mapping is enabled."

# ------------------------------------------------------------
# Record current recommendation objects
# ------------------------------------------------------------

echo ""
echo "Checking existing recommendation files..."

BEFORE_OBJECTS="$(
    docker compose exec -T localstack \
    awslocal s3api list-objects-v2 \
    --bucket "$S3_BUCKET" \
    --prefix "$S3_PREFIX" \
    --query 'Contents[].Key' \
    --output text 2>/dev/null || true
)"

echo "  Existing recommendation objects recorded."

# ------------------------------------------------------------
# Send Kinesis event
# ------------------------------------------------------------

echo ""
echo "Sending test recommendation event..."
echo ""

if ! MSYS_NO_PATHCONV=1 docker run --rm \
    --network "$NETWORK_NAME" \
    -v "$(pwd)/scripts:/scripts" \
    python:3.12-slim \
    bash -c "pip install --no-cache-dir boto3==1.42.24 >/dev/null && python /scripts/produce_event.py"; then

    print_error "Failed to send the Kinesis event.

Check:

  docker compose logs localstack"
    exit 1
fi

echo ""
echo "Kinesis event submitted successfully."

# ------------------------------------------------------------
# Wait for Lambda -> S3 processing
# ------------------------------------------------------------

echo ""
echo "Waiting for Lambda to process the event..."

FOUND_OBJECT=""

for ((elapsed=0; elapsed<MAX_WAIT_SECONDS; elapsed+=POLL_INTERVAL)); do

    CURRENT_OBJECTS="$(
        docker compose exec -T localstack \
        awslocal s3api list-objects-v2 \
        --bucket "$S3_BUCKET" \
        --prefix "$S3_PREFIX" \
        --query 'Contents[].Key' \
        --output text 2>/dev/null || true
    )"

    while IFS= read -r object; do
        [ -z "$object" ] && continue

        if ! printf '%s\n' "$BEFORE_OBJECTS" | tr '\t' '\n' | grep -Fxq "$object"; then
            FOUND_OBJECT="$object"
            break
        fi
    done <<< "$(printf '%s' "$CURRENT_OBJECTS" | tr '\t' '\n')"

    if [ -n "$FOUND_OBJECT" ]; then
        break
    fi

    echo "  Lambda has not produced the recommendation yet... ${elapsed}s"
    sleep "$POLL_INTERVAL"
done

# ------------------------------------------------------------
# Handle timeout
# ------------------------------------------------------------

if [ -z "$FOUND_OBJECT" ]; then
    print_error "Timed out after ${MAX_WAIT_SECONDS} seconds waiting for Lambda.

The Kinesis event was submitted, but no new recommendation
object appeared in S3.

Useful diagnostics:

  docker compose logs localstack

  docker compose exec -T localstack awslocal lambda list-event-source-mappings --function-name $LAMBDA_NAME

  docker compose exec -T localstack awslocal s3 ls s3://$S3_BUCKET/$S3_PREFIX --recursive

The Lambda may still be processing the event."
    exit 1
fi

# ------------------------------------------------------------
# Display generated recommendation
# ------------------------------------------------------------

echo ""
echo "========================================"
echo "Recommendation generated successfully"
echo "========================================"
echo ""
echo "S3 object:"
echo "  s3://$S3_BUCKET/$FOUND_OBJECT"
echo ""
echo "Recommendation JSON:"
echo ""
echo "----------------------------------------"

if ! docker compose exec -T localstack \
    awslocal s3 cp \
    "s3://$S3_BUCKET/$FOUND_OBJECT" -; then

    print_error "The recommendation object was found, but it could not be downloaded."
    exit 1
fi

echo ""
echo "----------------------------------------"
echo ""
echo "Streaming pipeline completed successfully."
echo ""
echo "Kinesis"
echo "   ↓"
echo "Lambda"
echo "   ↓"
echo "PostgreSQL / pgvector"
echo "   ↓"
echo "S3"
echo ""