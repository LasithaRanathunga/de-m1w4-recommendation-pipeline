import csv
import io

import boto3
import psycopg2


# -----------------------------------------------------------------------------
# Configuration
# -----------------------------------------------------------------------------

S3_ENDPOINT = "http://localstack:4566"
AWS_REGION = "us-east-1"

S3_BUCKET = "de-c1w4-data-lake"

USER_EMBEDDINGS_KEY = "embeddings/user_embeddings.csv"
ITEM_EMBEDDINGS_KEY = "embeddings/item_embeddings.csv"

POSTGRES_HOST = "postgres"
POSTGRES_PORT = 5432
POSTGRES_DATABASE = "recommendation_db"
POSTGRES_USER = "postgres"
POSTGRES_PASSWORD = "postgres"


# -----------------------------------------------------------------------------
# S3 client
# -----------------------------------------------------------------------------

s3 = boto3.client(
    "s3",
    endpoint_url=S3_ENDPOINT,
    aws_access_key_id="test",
    aws_secret_access_key="test",
    region_name=AWS_REGION,
)


# -----------------------------------------------------------------------------
# PostgreSQL connection
# -----------------------------------------------------------------------------

connection = psycopg2.connect(
    host=POSTGRES_HOST,
    port=POSTGRES_PORT,
    database=POSTGRES_DATABASE,
    user=POSTGRES_USER,
    password=POSTGRES_PASSWORD,
)

connection.autocommit = False


# -----------------------------------------------------------------------------
# Helper: read CSV from S3
# -----------------------------------------------------------------------------

def read_embeddings_from_s3(key):

    response = s3.get_object(
        Bucket=S3_BUCKET,
        Key=key,
    )

    content = response["Body"].read().decode("utf-8")

    reader = csv.DictReader(
        io.StringIO(content)
    )

    rows = list(reader)

    return rows


# -----------------------------------------------------------------------------
# Load user embeddings
# -----------------------------------------------------------------------------

print("Reading user embeddings from S3...")

user_rows = read_embeddings_from_s3(
    USER_EMBEDDINGS_KEY
)

print(
    f"User embeddings read from S3: "
    f"{len(user_rows)}"
)


# -----------------------------------------------------------------------------
# Load item embeddings
# -----------------------------------------------------------------------------

print("Reading item embeddings from S3...")

item_rows = read_embeddings_from_s3(
    ITEM_EMBEDDINGS_KEY
)

print(
    f"Item embeddings read from S3: "
    f"{len(item_rows)}"
)


# -----------------------------------------------------------------------------
# Validate embedding dimensions
# -----------------------------------------------------------------------------

for row in user_rows:

    vector = row["embedding"]

    values = vector.strip("[]").split(",")

    if len(values) != 32:
        raise ValueError(
            f"User {row['id']} has "
            f"{len(values)} dimensions instead of 32"
        )


for row in item_rows:

    vector = row["embedding"]

    values = vector.strip("[]").split(",")

    if len(values) != 32:
        raise ValueError(
            f"Item {row['id']} has "
            f"{len(values)} dimensions instead of 32"
        )


print("All embeddings have 32 dimensions.")


# -----------------------------------------------------------------------------
# Insert into PostgreSQL
# -----------------------------------------------------------------------------

cursor = connection.cursor()


print("\nClearing existing embeddings...")

cursor.execute(
    "TRUNCATE TABLE user_emb, item_emb;"
)


print("Loading user embeddings...")

for row in user_rows:

    cursor.execute(
        """
        INSERT INTO user_emb (id, embedding)
        VALUES (%s, %s::vector)
        """,
        (
            int(row["id"]),
            row["embedding"],
        ),
    )


print("Loading item embeddings...")

for row in item_rows:

    cursor.execute(
        """
        INSERT INTO item_emb (id, embedding)
        VALUES (%s, %s::vector)
        """,
        (
            row["id"],
            row["embedding"],
        ),
    )


connection.commit()


# -----------------------------------------------------------------------------
# Verify counts
# -----------------------------------------------------------------------------

cursor.execute(
    "SELECT COUNT(*) FROM user_emb;"
)

user_count = cursor.fetchone()[0]


cursor.execute(
    "SELECT COUNT(*) FROM item_emb;"
)

item_count = cursor.fetchone()[0]


print("\n=== POSTGRESQL VECTOR DATABASE ===")

print(f"Users loaded: {user_count}")
print(f"Items loaded: {item_count}")


# -----------------------------------------------------------------------------
# Verify vector dimensions directly in PostgreSQL
# -----------------------------------------------------------------------------

cursor.execute(
    """
    SELECT vector_dims(embedding)
    FROM user_emb
    LIMIT 1;
    """
)

user_dimensions = cursor.fetchone()[0]


cursor.execute(
    """
    SELECT vector_dims(embedding)
    FROM item_emb
    LIMIT 1;
    """
)

item_dimensions = cursor.fetchone()[0]


print(f"User vector dimensions: {user_dimensions}")
print(f"Item vector dimensions: {item_dimensions}")


# -----------------------------------------------------------------------------
# Verify sample records
# -----------------------------------------------------------------------------

print("\n=== SAMPLE USER EMBEDDING ===")

cursor.execute(
    """
    SELECT id, embedding
    FROM user_emb
    ORDER BY id
    LIMIT 1;
    """
)

print(cursor.fetchone())


print("\n=== SAMPLE ITEM EMBEDDING ===")

cursor.execute(
    """
    SELECT id, embedding
    FROM item_emb
    ORDER BY id
    LIMIT 1;
    """
)

print(cursor.fetchone())


# -----------------------------------------------------------------------------
# Cleanup
# -----------------------------------------------------------------------------

cursor.close()
connection.close()

print("\nEmbedding ingestion completed successfully.")