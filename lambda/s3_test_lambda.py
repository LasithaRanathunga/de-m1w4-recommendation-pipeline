import boto3

S3_ENDPOINT = "http://localstack:4566"
BUCKET_NAME = "de-c1w4-data-lake"
OBJECT_KEY = "lambda-tests/s3-test.txt"

s3 = boto3.client(
    "s3",
    endpoint_url=S3_ENDPOINT,
    aws_access_key_id="test",
    aws_secret_access_key="test",
    region_name="us-east-1",
)


def lambda_handler(event, context):
    test_content = "Hello from Lambda to LocalStack S3"

    print("Writing object to S3...")

    s3.put_object(
        Bucket=BUCKET_NAME,
        Key=OBJECT_KEY,
        Body=test_content.encode("utf-8"),
    )

    print("Reading object from S3...")

    response = s3.get_object(
        Bucket=BUCKET_NAME,
        Key=OBJECT_KEY,
    )

    content = response["Body"].read().decode("utf-8")

    print(f"Read content: {content}")

    return {
        "statusCode": 200,
        "body": {
            "bucket": BUCKET_NAME,
            "key": OBJECT_KEY,
            "content": content,
        },
    }