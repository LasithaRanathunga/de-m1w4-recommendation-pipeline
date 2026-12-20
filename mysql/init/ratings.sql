USE classicmodels;

DROP TABLE IF EXISTS ratings;

CREATE TABLE ratings (
    customerNumber INT NOT NULL,
    productCode VARCHAR(15) CHARACTER SET latin1 COLLATE latin1_swedish_ci NOT NULL,
    productRating TINYINT NOT NULL,

    PRIMARY KEY (customerNumber, productCode),

    FOREIGN KEY (customerNumber)
        REFERENCES customers(customerNumber),

    FOREIGN KEY (productCode)
        REFERENCES products(productCode),

    CHECK (productRating BETWEEN 1 AND 5)
);

INSERT INTO ratings (
    customerNumber,
    productCode,
    productRating
)
SELECT
    purchased.customerNumber,
    purchased.productCode,
    MOD(
        CRC32(
            CONCAT(
                purchased.customerNumber,
                ':',
                purchased.productCode
            )
        ),
        5
    ) + 1 AS productRating
FROM (
    SELECT DISTINCT
        o.customerNumber,
        od.productCode
    FROM orders o
    JOIN orderdetails od
        ON o.orderNumber = od.orderNumber
) AS purchased;