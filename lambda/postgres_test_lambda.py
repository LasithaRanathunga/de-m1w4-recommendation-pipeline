import socket


def lambda_handler(event, context):
    host = "postgres"
    port = 5432

    print(f"Testing connection to {host}:{port}")

    try:
        with socket.create_connection((host, port), timeout=5):
            print("PostgreSQL TCP connection successful")

        return {
            "statusCode": 200,
            "body": "PostgreSQL connection successful",
        }

    except Exception as e:
        print(f"PostgreSQL connection failed: {e}")

        return {
            "statusCode": 500,
            "body": f"PostgreSQL connection failed: {e}",
        }