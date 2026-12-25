import psycopg


def lambda_handler(event, context):
    print("Connecting to PostgreSQL...")

    connection = psycopg.connect(
        host="postgres",
        port=5432,
        dbname="recommendation_db",
        user="postgres",
        password="postgres",
    )

    try:
        with connection.cursor() as cursor:
            cursor.execute(
                "SELECT id, vector_dims(embedding) FROM user_emb WHERE id = %s",
                (103,),
            )

            row = cursor.fetchone()

            if row is None:
                raise RuntimeError("User 103 was not found")

            user_id, dimensions = row

            print(f"Found user: {user_id}")
            print(f"Embedding dimensions: {dimensions}")

            return {
                "statusCode": 200,
                "body": {
                    "user_id": user_id,
                    "embedding_dimensions": dimensions,
                },
            }

    finally:
        connection.close()