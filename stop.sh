#!/usr/bin/env bash

set -e

# ============================================================
# DE-C1W4 Recommendation Pipeline
#
# Stops the local project without deleting persistent data.
#
# This script:
#   - Stops all Docker Compose containers
#   - Preserves Docker volumes
#   - Preserves MySQL data
#   - Preserves PostgreSQL data
#   - Preserves LocalStack data
#   - Preserves Terraform state
#
# It does NOT:
#   - Run terraform destroy
#   - Delete Docker volumes
#   - Delete S3 data
#   - Delete PostgreSQL data
#   - Delete MySQL data
#
# Usage:
#
#   ./stop.sh
# ============================================================

print_error() {
    echo ""
    echo "ERROR: $1"
    echo ""
}

echo ""
echo "========================================"
echo "Stopping DE-C1W4 Recommendation Pipeline"
echo "========================================"
echo ""

# ------------------------------------------------------------
# Check Docker
# ------------------------------------------------------------

if ! command -v docker >/dev/null 2>&1; then
    print_error "Docker was not found.

Please install Docker Desktop."
    exit 1
fi

if ! docker info >/dev/null 2>&1; then
    print_error "Docker is installed but the Docker daemon is not running.

The project may already be stopped.

If Docker Desktop is running, try again."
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
# Show current status
# ------------------------------------------------------------

echo "Current container status:"
echo ""

docker compose ps

echo ""

# ------------------------------------------------------------
# Stop containers
# ------------------------------------------------------------

echo "Stopping Docker containers..."
echo ""

if ! docker compose down; then
    print_error "Docker Compose failed to stop the project.

Check:

  docker compose ps

and:

  docker compose logs"
    exit 1
fi

# ------------------------------------------------------------
# Verify containers stopped
# ------------------------------------------------------------

echo ""
echo "Verifying project shutdown..."

RUNNING_CONTAINERS="$(
    docker compose ps --status running --services 2>/dev/null || true
)"

if [ -n "$RUNNING_CONTAINERS" ]; then
    print_error "Some project containers are still running:

$RUNNING_CONTAINERS

Check:

  docker compose ps"
    exit 1
fi

# ------------------------------------------------------------
# Final message
# ------------------------------------------------------------

echo ""
echo "========================================"
echo "Project stopped successfully"
echo "========================================"
echo ""

echo "Docker containers:"
echo "  Stopped"

echo ""
echo "Persistent data:"
echo "  Preserved"

echo ""
echo "MySQL data:"
echo "  Preserved"

echo ""
echo "PostgreSQL data:"
echo "  Preserved"

echo ""
echo "LocalStack data:"
echo "  Preserved"

echo ""
echo "Terraform state:"
echo "  Preserved"

echo ""
echo "Nothing was destroyed."
echo ""
echo "To start the project again:"
echo ""
echo "  ./start.sh"
echo ""