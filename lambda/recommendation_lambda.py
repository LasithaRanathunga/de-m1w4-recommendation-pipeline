import base64
import json
import uuid
from datetime import datetime, timezone

import boto3
import psycopg


POSTGRES_HOST = "postgres"
POSTGRES_PORT = 5432
POSTGRES_DB = "recommendation_db"
POSTGRES_USER = "postgres"
POSTGRES_PASSWORD = "postgres"

S3_ENDPOINT = "http://localstack:4566"
S3_BUCKET = "de-c1w4-data-lake"
S3_PREFIX = "recommendations/"

TOP_N = 10


s3 = boto3.client(
    "s3",
    endpoint_url=S3_ENDPOINT,
    aws_access_key_id="test",
    aws_secret_access_key="test",
    region_name="us-east-1",
)


def get_recommendations(user_id):
    connection = psycopg.connect(
        host=POSTGRES_HOST,
        port=POSTGRES_PORT,
        dbname=POSTGRES_DB,
        user=POSTGRES_USER,
        password=POSTGRES_PASSWORD,
    )

    try:
        with connection.cursor() as cursor:
            cursor.execute(
                """
                SELECT
                    item.id AS item_id,
                    item.embedding <-> user_embedding.embedding AS distance
                FROM user_emb AS user_embedding
                CROSS JOIN item_emb AS item
                WHERE user_embedding.id = %s
                ORDER BY item.embedding <-> user_embedding.embedding
                LIMIT %s
                """,
                (user_id, TOP_N),
            )

            rows = cursor.fetchall()

            if not rows:
                raise RuntimeError(
                    f"No recommendations found for user {user_id}"
                )

            return [
                {
                    "item_id": item_id,
                    "distance": float(distance),
                }
                for item_id, distance in rows
            ]

    finally:
        connection.close()


def lambda_handler(event, context):
    print("Received Kinesis event:")
    print(json.dumps(event))

    recommendations_created = []

    for record in event.get("Records", []):
        encoded_data = record["kinesis"]["data"]

        event_data = json.loads(
            base64.b64decode(encoded_data).decode("utf-8")
        )

        user_id = event_data["user_id"]

        print(f"Processing event for user {user_id}")

        recommendations = get_recommendations(user_id)

        recommendation_result = {
            "recommendation_id": str(uuid.uuid4()),
            "user_id": user_id,
            "source_event": event_data,
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "recommendations": recommendations,
        }

        generated_at = datetime.fromisoformat(recommendation_result["generated_at"])
        object_key = f"{S3_PREFIX}{generated_at:%Y/%m/%d/%H}/user_{user_id}_{recommendation_result['recommendation_id']}.json"

        s3.put_object(
            Bucket=S3_BUCKET,
            Key=object_key,
            Body=json.dumps(
                recommendation_result,
                indent=2,
            ).encode("utf-8"),
            ContentType="application/json",
        )

        print(
            f"Recommendations written to "
            f"s3://{S3_BUCKET}/{object_key}"
        )

        recommendations_created.append(
            {
                "user_id": user_id,
                "s3_key": object_key,
                "recommendation_count": len(recommendations),
            }
        )

    return {
        "statusCode": 200,
        "recommendations_created": recommendations_created,
    }