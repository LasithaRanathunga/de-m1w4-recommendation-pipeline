import json
import boto3

STREAM_NAME = "de-c1w4-recommendations"
KINESIS_ENDPOINT = "http://localstack:4566"

kinesis = boto3.client(
    "kinesis",
    endpoint_url=KINESIS_ENDPOINT,
    aws_access_key_id="test",
    aws_secret_access_key="test",
    region_name="us-east-1",
)

event = {
    "user_id": 101,
    "item_id": "S10_1678",
    "event_type": "rating",
    "rating": 5,
}

response = kinesis.put_record(
    StreamName=STREAM_NAME,
    Data=json.dumps(event).encode("utf-8"),
    PartitionKey=f"user-{event['user_id']}",
)

print("Event sent successfully")
print(f"Event: {json.dumps(event)}")
print(f"Shard ID: {response['ShardId']}")
print(f"Sequence number: {response['SequenceNumber']}")