FROM quay.io/jupyter/pyspark-notebook@sha256:8ab12f21ea104480c3445ee96138de1a05d8f7f716af4ccae91413e069a169ca

USER root

# ------------------------------------------------------------------
# MySQL JDBC driver
# ------------------------------------------------------------------

ARG MYSQL_CONNECTOR_VERSION=9.6.0

RUN curl -fL \
    "https://repo1.maven.org/maven2/com/mysql/mysql-connector-j/${MYSQL_CONNECTOR_VERSION}/mysql-connector-j-${MYSQL_CONNECTOR_VERSION}.jar" \
    -o "${SPARK_HOME}/jars/mysql-connector-j-${MYSQL_CONNECTOR_VERSION}.jar"


# ------------------------------------------------------------------
# Hadoop AWS / S3A dependencies
# ------------------------------------------------------------------

ARG HADOOP_AWS_VERSION=3.5.0

RUN curl -fL \
    "https://repo1.maven.org/maven2/org/apache/hadoop/hadoop-aws/${HADOOP_AWS_VERSION}/hadoop-aws-${HADOOP_AWS_VERSION}.jar" \
    -o "${SPARK_HOME}/jars/hadoop-aws-${HADOOP_AWS_VERSION}.jar"

RUN curl -fL \
    "https://repo1.maven.org/maven2/software/amazon/awssdk/bundle/2.35.4/bundle-2.35.4.jar" \
    -o "${SPARK_HOME}/jars/bundle-2.35.4.jar"

RUN curl -fL \
    "https://repo1.maven.org/maven2/software/amazon/s3/analyticsaccelerator/analyticsaccelerator-s3/1.3.1/analyticsaccelerator-s3-1.3.1.jar" \
    -o "${SPARK_HOME}/jars/analyticsaccelerator-s3-1.3.1.jar"

RUN curl -fL \
    "https://repo1.maven.org/maven2/org/wildfly/openssl/wildfly-openssl/2.2.5.Final/wildfly-openssl-2.2.5.Final.jar" \
    -o "${SPARK_HOME}/jars/wildfly-openssl-2.2.5.Final.jar"

COPY spark-defaults.conf ${SPARK_HOME}/conf/spark-defaults.conf

# ------------------------------------------------------------------
# PySpark Python path
# ------------------------------------------------------------------

ENV PYTHONPATH="${SPARK_HOME}/python:${SPARK_HOME}/python/lib/py4j-0.10.9.9-src.zip"

RUN pip install --no-cache-dir duckdb boto3 psycopg2-binary

USER ${NB_UID}