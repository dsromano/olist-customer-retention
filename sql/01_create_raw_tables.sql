-- 01_create_raw_tables.sql
-- Creates schema "raw": one table per Olist CSV file, with the original
-- column names (including the source typos "lenght"), so every row can be
-- traced back to the file. Analysis views go in a separate schema (step 3).
--
-- Warning: this drops and rebuilds schema "raw". Anything that depends on it
-- (for example analysis views) is dropped too and must be recreated.

DROP SCHEMA IF EXISTS raw CASCADE;
CREATE SCHEMA raw;

-- One row per order. customer_id is per order, NOT per person.
-- Use customer_unique_id to identify a person.
CREATE TABLE raw.customers (
    customer_id               char(32)    PRIMARY KEY,
    customer_unique_id        char(32)    NOT NULL,
    customer_zip_code_prefix  varchar(5)  NOT NULL,  -- text: keeps leading zeros
    customer_city             text        NOT NULL,
    customer_state            char(2)     NOT NULL
);

-- No primary key: a zip prefix has many lat/lng points.
CREATE TABLE raw.geolocation (
    geolocation_zip_code_prefix  varchar(5)        NOT NULL,
    geolocation_lat              double precision  NOT NULL,
    geolocation_lng              double precision  NOT NULL,
    geolocation_city             text              NOT NULL,
    geolocation_state            char(2)           NOT NULL
);

CREATE TABLE raw.sellers (
    seller_id               char(32)    PRIMARY KEY,
    seller_zip_code_prefix  varchar(5)  NOT NULL,
    seller_city             text        NOT NULL,
    seller_state            char(2)     NOT NULL
);

CREATE TABLE raw.product_category_name_translation (
    product_category_name          text  PRIMARY KEY,
    product_category_name_english  text  NOT NULL
);

-- 610 products have no category. 2 categories have no English translation.
CREATE TABLE raw.products (
    product_id                  char(32)  PRIMARY KEY,
    product_category_name       text,
    product_name_lenght         integer,
    product_description_lenght  integer,
    product_photos_qty          integer,
    product_weight_g            integer,
    product_length_cm           integer,
    product_height_cm           integer,
    product_width_cm            integer
);

CREATE TABLE raw.orders (
    order_id                       char(32)     PRIMARY KEY,
    customer_id                    char(32)     NOT NULL REFERENCES raw.customers,
    order_status                   text         NOT NULL,
    order_purchase_timestamp       timestamp    NOT NULL,
    order_approved_at              timestamp,
    order_delivered_carrier_date   timestamp,
    order_delivered_customer_date  timestamp,
    order_estimated_delivery_date  timestamp    NOT NULL
);

-- One row per item in an order (order_item_id = 1, 2, 3 ...).
CREATE TABLE raw.order_items (
    order_id             char(32)       NOT NULL REFERENCES raw.orders,
    order_item_id        smallint       NOT NULL,
    product_id           char(32)       NOT NULL REFERENCES raw.products,
    seller_id            char(32)       NOT NULL REFERENCES raw.sellers,
    shipping_limit_date  timestamp      NOT NULL,
    price                numeric(10,2)  NOT NULL,
    freight_value        numeric(10,2)  NOT NULL,
    PRIMARY KEY (order_id, order_item_id)
);

-- One row per payment method used on an order.
CREATE TABLE raw.order_payments (
    order_id              char(32)       NOT NULL REFERENCES raw.orders,
    payment_sequential    smallint       NOT NULL,
    payment_type          text           NOT NULL,
    payment_installments  smallint       NOT NULL,
    payment_value         numeric(10,2)  NOT NULL,
    PRIMARY KEY (order_id, payment_sequential)
);

-- review_id is NOT unique on its own (98,410 ids for 99,224 rows),
-- and some orders have more than one review. (review_id, order_id) is unique.
CREATE TABLE raw.order_reviews (
    review_id                char(32)   NOT NULL,
    order_id                 char(32)   NOT NULL REFERENCES raw.orders,
    review_score             smallint   NOT NULL CHECK (review_score BETWEEN 1 AND 5),
    review_comment_title     text,
    review_comment_message   text,
    review_creation_date     timestamp  NOT NULL,
    review_answer_timestamp  timestamp  NOT NULL,
    PRIMARY KEY (review_id, order_id)
);
