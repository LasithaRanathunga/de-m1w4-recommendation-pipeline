from pyspark.sql import SparkSession


spark = (
    SparkSession.builder
    .appName("DE-C1W4-Inspect-Training-Data")
    .getOrCreate()
)

INPUT_PATH = "s3a://de-c1w4-data-lake/ratings_ml_training/"

training_df = spark.read.parquet(INPUT_PATH)

print("Training dataset schema:")
training_df.printSchema()

print("Training dataset count:")
print(training_df.count())

print("Training dataset sample:")
training_df.show(20, truncate=False)

print("Rating distribution:")
training_df.groupBy("productRating").count().orderBy("productRating").show()

spark.stop()