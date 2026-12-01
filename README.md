# Olist customer retention

Why do so few Olist customers buy a second time, and what could a retention (CRM) team do about it? This project takes the public Olist e-commerce data from raw CSV files to a PostgreSQL database, a tested SQL layer and a 6-page Power BI report.

## Answer
**Only 2.17% of customers ever bought on a second day** (2,053 of 94,693 customers with a first purchase from 2017-01 to 2018-08, full purchase history). Return purchases add only **2.19% of all purchase value**. The chance to come back is highest soon after the first order and falls with time.

So a retention team should start with 2 low-cost tests, each with a random no-contact holdout:
1. **A second-purchase journey from day 15 to day 90 after the first order** (first priority). 55% of returning customers came back within 90 days (median 74 days). Scenario: +0.5 pp on the 90-day repeat rate (1.31% → 1.81%) would mean about 364 more returning customers and about R$ 59.9k a year in gross value. The test needs about 9,600 customers per group, about 6 months in total.
2. **A low-cost win-back of "Lapsed higher-value" customers.** They are 21,499 customers with 41.1% of past purchase value, but in historical backtests they returned less often than recent customers. At +0.5 pp, the gross value is only about R$ 0.84 per contacted customer, so use email and no large discounts.

**First-order product category** is the strongest factor linked to a second purchase. First orders in fashion bags & accessories, bed bath & table and sports & leisure repeat within 180 days at 2.78% vs 1.79% for other categories. Use category as a test stratum and a content theme, not as a filter. Delivery delay and review score show smaller gaps (late 1.58% vs on time 2.03%).

All findings are associations, not causes. The scenarios are assumptions, not forecasts, and the values are gross (the data has no margin, contact cost or consent).

## Report
Power BI, 6 pages. Each page title states its takeaway.

| Page | Title |
|---|---|
| 1 Overview | Only 2.2% of customers bought a second time |
| 2 Cohorts | Retention is highest in month 1 (0.48%) and nearly halves by month 3 (0.26%) |
| 3 RFM segments | Lapsed higher-value customers hold 41% of past value, but return less often than recent customers |
| 4 Repeat drivers | First-order category is linked to repeat more than delivery or review |
| 5 CRM actions | Start with a second-purchase journey; test win-back at low cost |
| 6 Notes | Method, definitions and caveats |

![Page 1: Overview](report/images/page1.png)
![Page 2: Cohorts](report/images/page2.png)
![Page 3: RFM segments](report/images/page3.png)
![Page 4: Repeat drivers](report/images/page4.png)
![Page 5: CRM actions](report/images/page5.png)
![Page 6: Notes](report/images/page6.png)

## Question
1. What share of customers buy more than once?
2. How does retention change by first-purchase month (cohorts)?
3. Which RFM (Recency, Frequency, Monetary) segments exist, and what is each one worth?
4. Which first-order factors are linked to a second purchase: delivery delay, review score, product category, payment type, region?
5. What should a retention team do first?

## Data
[Brazilian E-Commerce Public Dataset by Olist](https://www.kaggle.com/datasets/olistbr/brazilian-ecommerce), about 100,000 orders from 2016 to 2018. License: CC BY-NC-SA 4.0. The raw files are not in this repository. Download them from Kaggle.

## Method
PostgreSQL 18 → SQL views (schema `analytics`) → Power BI (star schema, import mode).

- **Cohorts:** customers grouped by first-purchase month. Combined retention = sum of active customers / sum of eligible cohort sizes, never an average of cohort rates.
- **RFM:** snapshot on 2018-09-01. Recency and monetary scores 1–5. Frequency is "1 day" or "2+ days", because about 97% of customers bought on one day only. 6 segments.
- **Backtest:** the same RFM rules at 3 earlier dates (2017-12-01, 2018-01-15, 2018-03-04), then who returned in the next 180 days.
- **Repeat drivers:** repeat within 180 days by first-order factor, on 57,277 customers with full follow-up. Groups under 1,000 customers are hidden. 95% intervals: Wilson score.
- **Checks:** 25 SQL checks recompute each view from the raw tables. The report numbers were also recomputed with DuckDB on the raw CSV files.

## How to reproduce
1. Download the dataset zip from Kaggle and unzip the 9 CSV files into `data/raw/`.
2. Run the load script. It asks for your PostgreSQL password with hidden input:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\load_olist.ps1
   ```
3. The script creates the database `olist`, loads schema `raw`, and checks every row count.
4. Build the analysis views and run the checks. Every check must say OK:
   ```powershell
   powershell -ExecutionPolicy Bypass -File scripts\create_views.ps1
   ```
5. Open `report/Olist Project.pbip` in Power BI Desktop and select **Refresh**. The report reads from `localhost`, database `olist`. The repository has no data cache, so the first refresh loads everything.

| File | What it does |
|---|---|
| `sql/01_create_raw_tables.sql` | One table per CSV, with types, primary keys and foreign keys |
| `sql/02_load_raw.sql` | Loads the CSV files with `\copy` |
| `sql/03_check_load.sql` | Compares table row counts with the CSV row counts |
| `sql/10_analytics_views.sql` | Schema `analytics`: purchase orders, customers, cohort retention, RFM, repeat drivers, the RFM backtest, plus `dim_date` and `dim_customer` for the Power BI star schema |
| `sql/11_validate_views.sql` | 25 checks that recompute each view from the raw tables |
| `report/Olist Project.pbip` | The Power BI report as a project (model, measures and pages as text files) |
| `report/olist-theme.json` | The report theme (colours and fonts) |

## Definitions
- **Purchase:** an order that is not canceled or unavailable and has at least 1 item.
- **Customer:** `customer_unique_id`.
- **Repeat customer:** bought on 2 or more different days. Same-day orders are usually one basket split into 2 orders.
- **Repeat within 180 days:** a 2nd purchase day within 180 days of the first. Measured only for customers whose first purchase was on or before 2018-03-04, so everyone has the same follow-up time.
- **Order value:** item prices + freight, in R$.
- **Value from return purchases:** value of the 2nd and later purchase days / all value (2.19%).
- **History:** all purchases on every date. Each customer's first purchase and repeat status use the full history, so a 2016 buyer who came back in 2017 is a repeat customer in the 2016 cohort (no left-censoring).
- **Reported cohorts:** customers whose first purchase is from 2017-01-01 to 2018-08-31. The 2016 cohorts (290 people) and the months after 2018-08 (1 valid purchase) are too small to report.

## Data notes
- `customer_id` is one per order. A person is `customer_unique_id`: 99,441 ids, but 96,096 people.
- `review_id` is not unique on its own. The key is `(review_id, order_id)`.
- 610 products have no category. 2 categories have no English translation.
- About 16% of first-order reviews were written after the 2nd purchase, so the review factor partly uses later information.
- Column names keep the source spelling (`product_name_lenght`) so they match the files.

## Limitations
- Association, not cause. Category likely reflects what people need again, not something a CRM team can change.
- The 3 backtest snapshots overlap in time, so they are not independent tests.
- The data shows only Olist marketplace orders, not other sales channels, and has no contact consent, cost or margin.

## How AI was used
AI agents wrote the SQL, the checks, the analysis and the report specs. André chose the question and the definitions, reviewed the work, built the Power BI report himself and checked every number against the SQL checks. Every step, including the AI's mistakes and André's corrections, is in [AI-WORKLOG.md](AI-WORKLOG.md).

## License and credits
- Code, SQL and report files: [MIT](LICENSE).
- Report screenshots (`report/images/`): made from the Olist data, so they follow CC BY-NC-SA 4.0.
- Data: Olist, via Kaggle, CC BY-NC-SA 4.0. The data is not in this repository and is not covered by the MIT license.
- Independent analysis, not affiliated with Olist.
