from pyspark.sql import SparkSession
from pyspark.sql.functions import (
    col,
    count,
    countDistinct,
    sum,
    min,
    max,
    avg,
)


# -----------------------------------------------------------------------------
# Spark session
# -----------------------------------------------------------------------------

spark = (
    SparkSession.builder
    .appName("DE-C1W4-Validate-Training-Data")
    .getOrCreate()
)


# -----------------------------------------------------------------------------
# Input
# -----------------------------------------------------------------------------

INPUT_PATH = "s3a://de-c1w4-data-lake/ratings_ml_training/"


# -----------------------------------------------------------------------------
# Read training dataset
# -----------------------------------------------------------------------------

df = spark.read.parquet(INPUT_PATH)


# -----------------------------------------------------------------------------
# Basic dataset information
# -----------------------------------------------------------------------------

print("\n=== DATASET OVERVIEW ===")

print(f"Rows: {df.count()}")
print(f"Columns: {len(df.columns)}")

print("\nColumns:")
for column in df.columns:
    print(f"  - {column}")


# -----------------------------------------------------------------------------
# User / item / interaction counts
# -----------------------------------------------------------------------------

print("\n=== RECOMMENDATION DATA ===")

user_count = df.select("customerNumber").distinct().count()
item_count = df.select("productCode").distinct().count()
interaction_count = df.count()

print(f"Unique customers: {user_count}")
print(f"Unique products: {item_count}")
print(f"Interactions: {interaction_count}")


# -----------------------------------------------------------------------------
# Rating statistics
# -----------------------------------------------------------------------------

print("\n=== RATING STATISTICS ===")

df.select(
    min("productRating").alias("min_rating"),
    max("productRating").alias("max_rating"),
    avg("productRating").alias("average_rating"),
).show()

print("Rating distribution:")

(
    df.groupBy("productRating")
    .count()
    .orderBy("productRating")
    .show()
)


# -----------------------------------------------------------------------------
# Duplicate interaction check
# -----------------------------------------------------------------------------

print("\n=== DUPLICATE CHECK ===")

duplicate_groups = (
    df.groupBy("customerNumber", "productCode")
    .count()
    .filter(col("count") > 1)
)

duplicate_group_count = duplicate_groups.count()

print(f"Duplicate customer-product pairs: {duplicate_group_count}")

if duplicate_group_count == 0:
    print("No duplicate interactions found.")


# -----------------------------------------------------------------------------
# Null check
# -----------------------------------------------------------------------------

print("\n=== NULL CHECK ===")

null_counts = df.select(
    [
        sum(col(column).isNull().cast("int")).alias(column)
        for column in df.columns
    ]
)

null_counts.show(truncate=False)


# -----------------------------------------------------------------------------
# Customer interaction statistics
# -----------------------------------------------------------------------------

print("\n=== CUSTOMER INTERACTION STATISTICS ===")

(
    df.groupBy("customerNumber")
    .count()
    .select(
        min("count").alias("min_interactions"),
        max("count").alias("max_interactions"),
        avg("count").alias("avg_interactions"),
    )
    .show()
)


# -----------------------------------------------------------------------------
# Product interaction statistics
# -----------------------------------------------------------------------------

print("\n=== PRODUCT INTERACTION STATISTICS ===")

(
    df.groupBy("productCode")
    .count()
    .select(
        min("count").alias("min_interactions"),
        max("count").alias("max_interactions"),
        avg("count").alias("avg_interactions"),
    )
    .show()
)


# -----------------------------------------------------------------------------
# Sample interaction records
# -----------------------------------------------------------------------------

print("\n=== SAMPLE INTERACTIONS ===")

(
    df.select(
        "customerNumber",
        "productCode",
        "productRating",
    )
    .orderBy("customerNumber", "productCode")
    .show(20, truncate=False)
)


# -----------------------------------------------------------------------------
# Stop Spark
# -----------------------------------------------------------------------------

spark.stop()