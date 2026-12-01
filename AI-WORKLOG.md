# AI work log

How this project was built with AI agents: what the AI did, and what André checked or changed. One entry per step.

### 2026-11-19 · Choose the dataset and the question
- **André asked:** help to pick a public dataset and a business question for a first portfolio project (Power BI connected to PostgreSQL).
- **AI did:** compared dataset options and drafted the business question and five sub-questions.
- **André checked or changed:** chose the Olist dataset and the customer retention angle, based on his CRM experience.
- **Result:** project scope and plan written.

### 2026-11-24 · Load the raw data into PostgreSQL
- **André asked:** start the data load while he studies SQL. He downloaded the dataset from Kaggle.
- **AI did:** profiled the 9 CSV files (row counts, types, nulls, key uniqueness). Wrote the table definitions with primary and foreign keys, the load script, and a row-count check. Found that `review_id` is not unique and that `customer_id` is per order, not per person. Tested the full load on a temporary PostgreSQL server: 9 of 9 tables matched the file row counts, and a second run worked too.
- **André checked or changed:** *pending: André runs the script on his own database and reviews the table definitions.*
- **Result:** a repeatable load in about 8 seconds on the test server.

### 2026-11-24 · Run the load on André's database
- **André asked:** run the load on his own PostgreSQL database.
- **AI did:** gave him the command to run and checked the result.
- **André checked or changed:** ran the load on his own database. *Review of the table definitions still pending.*
- **Result:** database `olist` loaded on André's machine.

### 2026-11-24 · Analysis views and validation (step 3, draft)
- **André asked:** build the analysis layer while he studies.
- **AI did:** explored the edge cases that change the answer, then wrote 5 SQL views (purchase orders, customers, cohort retention, RFM, repeat drivers with 95% intervals) and 14 validation checks that recompute each view from the raw tables. Found that about 29% of people with 2+ orders only split one basket into 2 orders on the same day, so a repeat customer is defined by purchase days, not orders. Found a look-ahead risk: about 16% of first-order reviews were written after the second purchase. Renamed an overstated segment label ("big spender" was really the top 40%).
- **André checked or changed:** *pending: André confirms the 5 draft definitions and reviews the views.*
- **Result:** 14 of 14 checks pass on a temporary copy of the data. Each view answers in about 1 second.

### 2026-11-24 · Fix left-censoring in the analysis window
- **André asked:** whether cutting 2016 and Sep–Oct 2018 hides repeat buyers who bought in those months.
- **AI did:** measured it from the raw files: 9 real repeat buyers counted as one-time and 10 people in the wrong cohort (repeat rate 2.168% vs 2.173%). Changed the views so each customer's history uses all dates and the window only picks which cohorts to report. Added 3 checks (first purchase is the real first; cohorts and activity stay in the window; no purchase after the RFM snapshot). The wider data showed 1 order with no payment row, now labelled "unknown". Rewrote one join that ran 100x slower.
- **André checked or changed:** spotted the issue himself and asked for the fix.
- **Result:** 17 of 17 checks pass on a temporary copy. Reported numbers barely move (2,053 repeat customers of 94,693); the logic is now correct.

### 2026-11-24 · Confirm the metric definitions
- **André asked:** to confirm the 4 definitions after the history fix.
- **AI did:** marked them as final in the README and in the project's metric notes.
- **André checked or changed:** confirmed all 4: purchase (not canceled or unavailable, at least 1 item), repeat customer (2+ different purchase days), order value (price + freight), and full history with reported cohorts 2017-01 to 2018-08. *Review of the SQL files still pending.*
- **Result:** definitions are final for the rest of the project.

### 2026-11-24 · Build the views on André's database
- **André asked:** build the analysis views on his own database.
- **AI did:** gave him the command to run and what a good result looks like.
- **André checked or changed:** ran the views script on his own database.
- **Result:** 17 of 17 checks pass on André's database. Step 3 is done, except André's own review of the SQL files.

### 2026-11-24 · Helper views for the Power BI star schema
- **André asked:** add a date table and a customer table for the Power BI model.
- **AI did:** added `dim_date` (every day 2016–2018) and `dim_customer` (one row per person with the RFM segment; people outside the reported cohorts are "7 Not scored"), plus 5 checks (22 in total). A new check found a real bug: the date list lost 1 day because of a Brazil daylight-saving change; fixed by building the dates without a time zone. Also found that RFM scores could change between runs when people were tied; added a fixed tie-breaker (the "Lapsed higher-value" pool is now 21,499 people, 41.1% of value, the same on every run).
- **André checked or changed:** asked for the views and ran them on his own database.
- **Result:** 22 of 22 checks pass on a temporary copy and on André's database; the script takes about 13 seconds.

### 2026-11-24 · Connect Power BI to PostgreSQL (step 4, started)
- **André asked:** connect Power BI Desktop to the database.
- **AI did:** gave the connection settings and the star schema plan: `purchase_orders` as the fact table, linked many-to-one to `dim_date` and `dim_customer`; `cohort_retention` and `repeat_drivers` stay separate because they are already summarized.
- **André checked or changed:** connected Power BI to his database. *Loading the views and building the model is next.*
- **Result:** Power BI is connected to the `olist` database.

### 2026-11-25 · Build the Power BI model (step 4)
- **André asked:** a guide to load the views and build the star schema, and a check of his model.
- **AI did:** gave the steps with the exact column names (5 views, Auto date/time off, 2 many-to-one relationships, date table, month and weekday sort order) and checked his Model view screenshot.
- **André checked or changed:** built the whole model himself in Power BI Desktop.
- **Result:** star schema done: `purchase_orders` linked to `dim_date` and `dim_customer`; the 2 summary views stay separate.

### 2026-11-25 · Plan the report (step 5)
- **André asked:** plan the DAX measures and the report pages for the 5 sub-questions.
- **AI did:** wrote the measures (repeat rate with a 95% interval, weighted cohort retention, RFM value share, driver rates with error bars, a what-if reactivation scenario), a 6-page layout and a table of numbers each measure must match. Found that the earlier "4.2% of value from repeat buyers" includes their first order; the value of the return purchases alone is 2.2%. Proposed both as draft definitions.
- **André checked or changed:** *pending: confirm the 2 value-share definitions.*
- **Result:** plan ready for André to build.

### 2026-11-25 · Choose the value-share number for the report
- **André asked:** a clear comparison of the two value-share numbers before he chose one.
- **AI did:** split all purchase value into one-time buyers (95.79%), repeat customers' first orders (2.02%) and their return purchases (2.19%), with a diagram and the trade-offs. Showed that repeat customers' first orders are not larger than one-time buyers' (R$ 150.50 vs R$ 160.68).
- **André checked or changed:** chose "value from return purchases" (2.19%) as the headline and kept "value from repeat customers, first order included" (4.21%) as a labelled second number.
- **Result:** both definitions are final; the report plan has no open decisions.

### 2026-11-26 · Build the report pages (step 5, in progress)
- **André asked:** a visual-by-visual build list with exact measure names, then checks on his pages.
- **AI did:** rewrote the page plan as one table per page (27 visuals, exact fields, labels and filters). Found and fixed 4 problems in its own plan while André built: a line chart axis setting that sorted months by value; a bar chart sort that broke ordered groups; RFM measures that replaced each segment's filter, so every segment showed the total (fixed with KEEPFILTERS); and a what-if parameter type that allowed only 0%.
- **André checked or changed:** built every visual himself, spotted the wrong month order, the segment totals and the 0 scenario values, and asked for each fix.
- **Result:** pages 1–5 are built; André confirmed the fixes work. Still to do: the recommendations text and the notes page.

### 2026-11-26 · Draft the CRM recommendations (sub-question 5)
- **André asked:** a draft of 3 recommendations with numbers.
- **AI did:** sized each idea from the data: the lapsed higher-value pool (21,499 people, R$ 6.45M, 41.1% of value), the timing of second purchases (55% within 90 days), and the categories where customers return more often (2.78% vs 1.79%). Added scenario ranges and the sample size a holdout test would need (about 13,700 customers per group).
- **André checked or changed:** *pending: review of the draft.*
- **Result:** draft ready for review.

### 2026-11-26 · External review of the recommendations
- **André asked:** a prompt to have a second AI model review the recommendations, then a revision that accepts valid points and contests the rest.
- **AI did:** wrote the review prompt (data, definitions, checklist, output format). After the review, it tested the main claims with the data instead of arguing them. A backtest (segments built 6 months before the data end, then checked for returns) showed that the "lapsed higher-value" customers return least often (0.95%) of all segments, so the win-back moved from first priority to a low-cost test. It also changed the test metric to 90-day repeat (about 6 months instead of about 10.5), used value per returning customer instead of per order, and explained two numbers the reviewer marked as errors (a snapshot cut-off and rounding).
- **André checked or changed:** ran the review in the other model, saved it, and asked for the point-by-point revision. *Review of revision 2 pending.*
- **Result:** revised recommendations with a point-by-point response.

### 2026-11-26 · Final recommendations after a second review round
- **André asked:** a second review round in the other AI model, then a final version.
- **AI did:** prepared the round 2 files without personal details. The reviewer reran the analysis script and reproduced every number, then asked for 5 changes; all 5 were accepted. The AI aligned the scenario with the test's 90-day window (about R$ 59.9k a year, gross), made the test include all customers with category as a stratum (a category-only test would take about 17 months instead of about 6), repeated the backtest at 3 dates (same ranking each time), and split win-back value into full rollout vs test group.
- **André checked or changed:** ran both review rounds and decided to iterate until the plan converged.
- **Result:** final recommendations with evidence, test design and report changes.

### 2026-11-26 · Add the RFM backtest view
- **André asked:** turn the backtest into a SQL view for the report, and list what he must change in Power BI.
- **AI did:** wrote `analytics.rfm_backtest` (segments at 3 past dates, return rate in the next 180 days with 95% intervals) and 3 new checks that recount it from the raw tables (25 checks in total). The first check version took over 5 minutes; a rewrite brought the whole check file to 14 seconds. Tested on a temporary copy of the database: 25 of 25 OK and the same numbers as the earlier analysis. Wrote a step-by-step change list for the Power BI file.
- **André checked or changed:** *pending: run the views script on his database and update the report.*
- **Result:** the backtest is now part of the reproducible SQL layer, not a one-off query.

### 2026-11-29 · Apply the final recommendations to the report
- **André asked:** a guided walk through the report change list (load the backtest view, new page 5 scenario, backtest chart, page 1 labels, notes page, recommendations text), with every step checked against expected numbers.
- **AI did:** gave the steps, the DAX measures and the texts to paste, then checked each screenshot against the SQL check numbers. It found 4 problems on the way: a scenario measure with the wrong name, a card that lost its segment filter (it showed 100% instead of 41.1%), automatic "thousands" units that hid the exact values, and a daily line chart that included months outside the analysis window. It also made one mistake of its own: it listed 41.10% as the expected value, but the true value is 41.13% (41.1% rounded).
- **André checked or changed:** reran the views script on his database (25 of 25 checks OK), built every change himself, and caught that the 41.13% did not match the 41.10% he was told to expect.
- **Result:** all report changes are in, and every number matches the SQL checks. Next: report design and storytelling.

### 2026-12-01 · Report design and storytelling
- **André asked:** turn the 6 report pages into a story: one takeaway title per page and chart, a colour theme, a fixed layout grid, and a check of every page from his screenshots.
- **AI did:** proposed the page and chart titles, a theme file (`report/olist-theme.json`: grey for context, one orange accent for the point of each page), canvas size previews (1280 × 720 vs 1920 × 1080) and exact positions for every visual. It then checked each page screenshot for numbers, format and honesty. Main findings: a Y-axis that started at 0.15% and made the retention drop look about 3× steeper; a backtest chart where 2 small segments stretched the scale and hid the gaps the title was about; a bar chart sorted so the top categories were hidden below the scroll; a total row that only covered groups with 1,000+ customers; and a page title ("…return least often") that the backtest does not support. Two of its own mistakes: the first layout grid added up to the wrong width, and its fix for a blank cohort cell ("show items with no data") did not work. The real cause was in the data model, and it gave a month table and a new measure instead.
- **André checked or changed:** built every page himself. He chose the 1280 × 720 canvas after the previews, rejected a 20 pt card value that looked wrong next to the 28 pt cards, removed backgrounds that looked odd, kept the table spacing and the slicer style his own way, found the workaround for a text colour that would not change, and approved the corrected page 3 title.
- **Result:** 6 finished pages with takeaway titles, and every number still matches the SQL checks. Clarification of the 2026-11-26 entry: "return least often (0.95%)" is true only at the 2018-03-04 backtest date, and only by 0.01 pp over lapsed one-time buyers (0.96%). The report now says "less often than recent customers", which holds at all 3 dates.

### 2026-12-01 · Put the report in the repo without data
- **André asked:** check whether the Power BI project file (.pbip) he saved is free of data, and add it to the repo.
- **AI did:** inspected the saved project folders. It found that one file (`.pbi/cache.abf`, about 15 MB) holds the imported data, and one local settings file is tied to the computer. Everything else is text: model, measures, pages and theme. It added both files and `*.pbix` to `.gitignore`, copied the project into `report/`, and tested the ignore rules with a dry run in a throwaway git repo. Only the text files would be committed.
- **André checked or changed:** saved the project from Power BI and approved the copy.
- **Result:** the report can be published as readable text files. The data stays local and must be refreshed from the user's own PostgreSQL database.

### 2026-12-01 · README, license and screenshots
- **André asked:** a README for the repo, a code license, the report pages as images, and a second copy of the report project after Power BI was closed.
- **AI did:** wrote the README (answer first, report pages, method, how to reproduce, definitions, limitations, how AI was used) and added an MIT license for the code. It kept a one-time local utility script out of the repo. It copied the report project again after Power BI was closed and compared every file by hash: 94 of 94 matched. It reviewed the 6 page screenshots and found that the page 5 subtitle said "3 tests" while the page and the README describe 2 tests plus category as a test stratum. It pointed the README image links to the real file names, marked the screenshots as CC BY-NC-SA (they come from the data), and replaced local folder paths in 2 script comments with relative paths.
- **André checked or changed:** chose the MIT license, chose to leave the utility script out, asked for the second copy check, exported the 6 screenshots, and changed the page 5 subtitle in Power BI himself.
- **Result:** the repo is ready for its first commit: 110 files, all text except the 6 screenshots. The raw data, the Power BI data cache and the local settings are excluded.

### 2026-12-01 · Publish the repo
- **André asked:** a last privacy and security check, then the first commit and a public GitHub repo.
- **AI did:** scanned the 110 files for secrets, personal details, local paths, row-level data and image metadata (none found), made the first commit, created the public repo and pushed it. It checked that GitHub has the same 110 files, that no excluded file was uploaded, and that the README shows all 6 page images.
- **André checked or changed:** asked for the extra check before the commit, reviewed the file list, and approved the commit and the push.
- **Result:** the project is public, with code, report and documentation, and without the raw data.

## Project summary
- **Steps:** 22 logged steps from 2026-11-19 to 2026-12-01.
- **What the AI did:** proposed the dataset and question; wrote the load scripts, the SQL views and 25 validation checks; recomputed the key numbers with a second tool (DuckDB); designed the Power BI model, measures and page specs; drafted the CRM recommendations and revised them after 2 external review rounds; checked every page from screenshots; wrote the README; and ran the privacy checks before publishing.
- **What André did:** chose the project and approved every metric definition; ran every script on his own database; built the whole Power BI report himself; caught mismatches between numbers; rejected or changed several AI suggestions on layout and text; asked for the external reviews; and approved each commit.
- **AI mistakes found and fixed:** a left-censoring error in the first analysis window, a page title the data did not support, a layout grid with the wrong width, and a Power BI fix that did not work. Each one is in its entry above.
- **Time saved:** about 15–25 hours compared with doing the SQL, checks and documentation by hand. This is a rough estimate, not a measurement.
