from pyspark.sql import SparkSession
from pyspark.sql.functions import (
    col,
    max as spark_max,
    min as spark_min,
)

import csv
import os


INPUT_PATH = "s3a://de-c1w4-data-lake/ratings_ml_training/"

USER_OUTPUT_PATH = "/home/jovyan/work/embeddings/user_embeddings.csv"
ITEM_OUTPUT_PATH = "/home/jovyan/work/embeddings/item_embeddings.csv"


spark = (
    SparkSession.builder
    .appName("DE-C1W4-Controlled-Embedding-Generation")
    .getOrCreate()
)


# -----------------------------------------------------------------------------
# Load training data
# -----------------------------------------------------------------------------

df = spark.read.parquet(INPUT_PATH)

print("Training dataset:")
print(f"Rows: {df.count()}")
df.printSchema()


# -----------------------------------------------------------------------------
# Stable category mappings
# -----------------------------------------------------------------------------

product_lines = [
    row["productLine"]
    for row in (
        df.select("productLine")
        .distinct()
        .orderBy("productLine")
        .collect()
    )
]

product_scales = [
    row["productScale"]
    for row in (
        df.select("productScale")
        .distinct()
        .orderBy("productScale")
        .collect()
    )
]


print("\nProduct lines:")
for index, value in enumerate(product_lines):
    print(f"{index}: {value}")


print("\nProduct scales:")
for index, value in enumerate(product_scales):
    print(f"{index}: {value}")


# -----------------------------------------------------------------------------
# Validate expected dimensionality
# -----------------------------------------------------------------------------

if len(product_lines) != 7:
    raise ValueError(
        f"Expected 7 product lines, found {len(product_lines)}"
    )

if len(product_scales) != 8:
    raise ValueError(
        f"Expected 8 product scales, found {len(product_scales)}"
    )


# -----------------------------------------------------------------------------
# Numeric normalization ranges
#
# We use three numeric features:
#
#   1. buyPrice
#   2. MSRP
#   3. quantityInStock
#
# 7 + 8 + 3 + 14 = 32 dimensions
# -----------------------------------------------------------------------------

numeric_columns = [
    "buyPrice",
    "MSRP",
    "quantityInStock",
]

numeric_ranges = {}

for column_name in numeric_columns:
    row = df.select(
        spark_min(column_name).alias("min_value"),
        spark_max(column_name).alias("max_value"),
    ).first()

    numeric_ranges[column_name] = (
        float(row["min_value"]),
        float(row["max_value"]),
    )


print("\nNumeric ranges:")

for column_name, (minimum, maximum) in numeric_ranges.items():
    print(
        f"{column_name}: "
        f"min={minimum}, "
        f"max={maximum}"
    )


# -----------------------------------------------------------------------------
# Helper functions
# -----------------------------------------------------------------------------

def normalize(value, minimum, maximum):
    if maximum == minimum:
        return 0.0

    return (float(value) - minimum) / (maximum - minimum)


def one_hot(value, categories):
    return [
        1.0 if value == category else 0.0
        for category in categories
    ]


# -----------------------------------------------------------------------------
# Create item embedding
#
# Dimensions:
#
#   1-7    -> productLine one-hot
#   8-15   -> productScale one-hot
#   16-18  -> normalized numeric features
#   19-32  -> productLine × numeric interactions
#
# Total = 32
# -----------------------------------------------------------------------------

def create_item_embedding(row):

    product_line = row["productLine"]
    product_scale = row["productScale"]

    buy_price = float(row["buyPrice"])
    msrp = float(row["MSRP"])
    quantity = float(row["quantityInStock"])

    # Normalize numeric features
    buy_price_norm = normalize(
        buy_price,
        *numeric_ranges["buyPrice"],
    )

    msrp_norm = normalize(
        msrp,
        *numeric_ranges["MSRP"],
    )

    quantity_norm = normalize(
        quantity,
        *numeric_ranges["quantityInStock"],
    )

    # Categorical features
    line_vector = one_hot(
        product_line,
        product_lines,
    )

    scale_vector = one_hot(
        product_scale,
        product_scales,
    )

    # Numeric features
    numeric_vector = [
        buy_price_norm,
        msrp_norm,
        quantity_norm,
    ]

    # Product-line × numeric interactions
    #
    # 7 product lines × 2 numeric signals
    # = 14 dimensions
    #
    # We use buyPrice and MSRP here.
    interaction_vector = []

    for line_value in line_vector:
        interaction_vector.append(
            line_value * buy_price_norm
        )

        interaction_vector.append(
            line_value * msrp_norm
        )

    embedding = (
        line_vector
        + scale_vector
        + numeric_vector
        + interaction_vector
    )

    if len(embedding) != 32:
        raise ValueError(
            f"Expected 32 dimensions, found {len(embedding)}"
        )

    return embedding


# -----------------------------------------------------------------------------
# Generate item embeddings
# -----------------------------------------------------------------------------

print("\nGenerating item embeddings...")

item_rows = (
    df.select(
        "productCode",
        "productLine",
        "productScale",
        "buyPrice",
        "MSRP",
        "quantityInStock",
    )
    .dropDuplicates(["productCode"])
    .orderBy("productCode")
    .collect()
)

item_embeddings = []

for row in item_rows:

    embedding = create_item_embedding(row)

    item_embeddings.append(
        (
            row["productCode"],
            embedding,
        )
    )


print(f"Generated {len(item_embeddings)} item embeddings.")


# -----------------------------------------------------------------------------
# Create user embeddings
#
# Each user's embedding is a rating-weighted average of the item
# embeddings for products they interacted with.
# -----------------------------------------------------------------------------

print("\nGenerating user embeddings...")

item_embedding_map = {
    product_id: embedding
    for product_id, embedding in item_embeddings
}


user_rows = (
    df.select(
        "customerNumber",
        "productCode",
        "productRating",
    )
    .orderBy(
        "customerNumber",
        "productCode",
    )
    .collect()
)


user_vectors = {}


for row in user_rows:

    customer_id = row["customerNumber"]
    product_id = row["productCode"]
    rating = float(row["productRating"])

    if product_id not in item_embedding_map:
        raise ValueError(
            f"No item embedding found for product {product_id}"
        )

    item_vector = item_embedding_map[product_id]

    if customer_id not in user_vectors:

        user_vectors[customer_id] = {
            "weighted_sum": [0.0] * 32,
            "rating_sum": 0.0,
        }

    user_vectors[customer_id]["rating_sum"] += rating

    for index in range(32):

        user_vectors[customer_id]["weighted_sum"][index] += (
            rating * item_vector[index]
        )


user_embeddings = []


for customer_id, values in sorted(user_vectors.items()):

    rating_sum = values["rating_sum"]

    if rating_sum == 0:
        raise ValueError(
            f"Customer {customer_id} has a rating sum of zero"
        )

    embedding = [
        value / rating_sum
        for value in values["weighted_sum"]
    ]

    if len(embedding) != 32:
        raise ValueError(
            f"Customer {customer_id} does not have "
            f"a 32-dimensional embedding"
        )

    user_embeddings.append(
        (
            customer_id,
            embedding,
        )
    )


print(f"Generated {len(user_embeddings)} user embeddings.")


# -----------------------------------------------------------------------------
# Convert vectors to CSV strings
# -----------------------------------------------------------------------------

def vector_to_string(vector):

    return "[" + ",".join(
        f"{value:.8f}"
        for value in vector
    ) + "]"


item_csv_rows = [
    (
        product_id,
        vector_to_string(embedding),
    )
    for product_id, embedding in item_embeddings
]


user_csv_rows = [
    (
        customer_id,
        vector_to_string(embedding),
    )
    for customer_id, embedding in user_embeddings
]


# -----------------------------------------------------------------------------
# Write actual CSV files
#
# Spark's .write.csv() creates a directory containing part files.
# Here we need actual CSV files because they will later be loaded
# into PostgreSQL / pgvector and can also be uploaded to S3.
# -----------------------------------------------------------------------------

os.makedirs(
    os.path.dirname(ITEM_OUTPUT_PATH),
    exist_ok=True,
)


with open(
    ITEM_OUTPUT_PATH,
    "w",
    newline="",
    encoding="utf-8",
) as file:

    writer = csv.writer(file)

    writer.writerow([
        "id",
        "embedding",
    ])

    writer.writerows(item_csv_rows)


with open(
    USER_OUTPUT_PATH,
    "w",
    newline="",
    encoding="utf-8",
) as file:

    writer = csv.writer(file)

    writer.writerow([
        "id",
        "embedding",
    ])

    writer.writerows(user_csv_rows)


# -----------------------------------------------------------------------------
# Final validation
# -----------------------------------------------------------------------------

if len(item_embeddings) != 109:
    raise ValueError(
        f"Expected 109 item embeddings, "
        f"found {len(item_embeddings)}"
    )


if len(user_embeddings) != 98:
    raise ValueError(
        f"Expected 98 user embeddings, "
        f"found {len(user_embeddings)}"
    )


if any(len(vector) != 32 for _, vector in item_embeddings):
    raise ValueError(
        "At least one item embedding is not 32-dimensional"
    )


if any(len(vector) != 32 for _, vector in user_embeddings):
    raise ValueError(
        "At least one user embedding is not 32-dimensional"
    )


# -----------------------------------------------------------------------------
# Summary
# -----------------------------------------------------------------------------

print("\n=== EMBEDDING GENERATION COMPLETE ===")

print(f"Item embeddings: {len(item_embeddings)}")
print(f"User embeddings: {len(user_embeddings)}")

print("\nEmbedding dimensions:")
print("  Item: 32")
print("  User: 32")

print("\nEmbedding structure:")
print("  Product line one-hot: 7")
print("  Product scale one-hot: 8")
print("  Numeric features: 3")
print("  Product-line interactions: 14")
print("  Total: 32")

print(f"\nItem output:")
print(ITEM_OUTPUT_PATH)

print("\nUser output:")
print(USER_OUTPUT_PATH)

print("\nSample item embedding:")
print(item_csv_rows[0])

print("\nSample user embedding:")
print(user_csv_rows[0])


spark.stop()