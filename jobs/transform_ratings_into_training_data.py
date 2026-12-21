from pyspark.sql import SparkSession
from pyspark.sql.functions import col


# -----------------------------------------------------------------------------
# Configuration
# -----------------------------------------------------------------------------

MYSQL_URL = "jdbc:mysql://mysql:3306/classicmodels"

MYSQL_PROPERTIES = {
    "user": "root",
    "password": "root",
    "driver": "com.mysql.cj.jdbc.Driver",
}

OUTPUT_PATH = "s3a://de-c1w4-data-lake/ratings_ml_training/"


# -----------------------------------------------------------------------------
# Spark session
# -----------------------------------------------------------------------------

spark = (
    SparkSession.builder
    .appName("DE-C1W4-Ratings-ML-Training-ETL")
    .getOrCreate()
)


# -----------------------------------------------------------------------------
# Read source tables from MySQL
# -----------------------------------------------------------------------------

ratings_df = (
    spark.read
    .jdbc(
        url=MYSQL_URL,
        table="ratings",
        properties=MYSQL_PROPERTIES,
    )
)

customers_df = (
    spark.read
    .jdbc(
        url=MYSQL_URL,
        table="customers",
        properties=MYSQL_PROPERTIES,
    )
)

products_df = (
    spark.read
    .jdbc(
        url=MYSQL_URL,
        table="products",
        properties=MYSQL_PROPERTIES,
    )
)


# -----------------------------------------------------------------------------
# Join ratings with products and customers
# -----------------------------------------------------------------------------

training_df = (
    ratings_df.alias("r")
    .join(
        products_df.alias("p"),
        col("r.productCode") == col("p.productCode"),
        "inner",
    )
    .join(
        customers_df.alias("c"),
        col("r.customerNumber") == col("c.customerNumber"),
        "inner",
    )
    .select(
        col("r.customerNumber"),
        col("c.city"),
        col("c.state"),
        col("c.postalCode"),
        col("c.country"),
        col("c.creditLimit"),
        col("r.productCode"),
        col("p.productLine"),
        col("p.productScale"),
        col("p.quantityInStock"),
        col("p.buyPrice"),
        col("p.MSRP"),
        col("r.productRating"),
    )
)


# -----------------------------------------------------------------------------
# Inspect the resulting dataset
# -----------------------------------------------------------------------------

print("Training dataset schema:")
training_df.printSchema()

print("Training dataset count:")
print(training_df.count())

print("Training dataset sample:")
training_df.show(10, truncate=False)


# -----------------------------------------------------------------------------
# Write training dataset to S3 as partitioned Parquet
# -----------------------------------------------------------------------------

(
    training_df
    .write
    .mode("overwrite")
    .partitionBy("customerNumber")
    .parquet(OUTPUT_PATH)
)


print(f"Training dataset written to: {OUTPUT_PATH}")


# -----------------------------------------------------------------------------
# Stop Spark
# -----------------------------------------------------------------------------

spark.stop()