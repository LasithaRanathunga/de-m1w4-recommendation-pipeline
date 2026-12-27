resource "aws_s3_bucket" "data_lake" {
  bucket = "de-c1w4-data-lake"
}

resource "aws_kinesis_stream" "recommendations" {
  name        = "de-c1w4-recommendations"
  shard_count = 1
}

resource "aws_iam_role" "lambda" {
  name = "de-c1w4-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Principal = {
          Service = "lambda.amazonaws.com"
        }

        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "lambda" {
  name = "de-c1w4-lambda-policy"
  role = aws_iam_role.lambda.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]

        Resource = "*"
      },
      {
        Effect = "Allow"

        Action = [
          "s3:GetBucketLocation",
          "s3:PutObject"
        ]

        Resource = [
          aws_s3_bucket.data_lake.arn,
          "${aws_s3_bucket.data_lake.arn}/*"
        ]
      }
    ]
  })
}

resource "aws_lambda_function" "recommendation" {
  function_name = "de-c1w4-recommendation-lambda"

  role = aws_iam_role.lambda.arn

  runtime = "python3.12"
  handler = "recommendation_lambda.lambda_handler"

  filename         = "${path.module}/../lambda/recommendation_lambda.zip"
  source_code_hash = filebase64sha256("${path.module}/../lambda/recommendation_lambda.zip")

  timeout     = 30
  memory_size = 128

  environment {
    variables = {
      POSTGRES_HOST     = "postgres"
      POSTGRES_PORT     = "5432"
      POSTGRES_DB       = "recommendation_db"
      POSTGRES_USER     = "postgres"
      POSTGRES_PASSWORD = "postgres"

      S3_ENDPOINT = "http://localstack:4566"
      S3_BUCKET   = "de-c1w4-data-lake"
    }
  }

  depends_on = [
    aws_iam_role_policy.lambda
  ]
}

resource "aws_lambda_event_source_mapping" "recommendations" {
  event_source_arn  = aws_kinesis_stream.recommendations.arn
  function_name     = aws_lambda_function.recommendation.arn
  starting_position = "LATEST"
  batch_size        = 1

  depends_on = [
    aws_lambda_function.recommendation,
    aws_kinesis_stream.recommendations
  ]
}
