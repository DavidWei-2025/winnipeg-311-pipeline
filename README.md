# Winnipeg 311 Pipeline

A daily data pipeline that loads City of Winnipeg 311 service requests, cleans them, and turns them into a Power BI report on how quickly city services respond, with a focus on winter services such as snow clearing.

> **Status:** The pipeline (Bronze, Silver, Gold) and a four-page Power BI report work end to end. Scheduling is next. See the [roadmap](#roadmap).

![Overview page of the Power BI report](reports/screenshots/overview.png)

## Why I'm building this

I'm a Data Science and Machine Learning student at RRC Polytech in Winnipeg. I wanted a project that works like a real data pipeline: real data that changes every day, layered storage, data quality checks, tests and clear documentation.

I also wanted it to answer questions people in Winnipeg care about, especially in winter:

1. How many requests does the city receive, and how big are the winter peaks?
2. Which services take the longest to close?
3. How many requests are still open, and how old are they?
4. How much does a snowy winter change the work of 311?

## What the data shows

Numbers below use data up to December 23, 2026.

**Requests are growing, led by garbage and recycling.** The pipeline holds 2,955,578 cases opened since 2019. Garbage and recycling is the largest service group (535,000 cases), and its volume roughly doubled from 2019 to 2025 (from about 3,600 to about 7,000 cases a month).

**Most requests close in days, but some services have a very long tail.** For service requests that need work in the field, the median time to close is 3.7 days, but 1 in 10 takes more than 47 days. Roads and sidewalks have a median of 13.7 days and a 90th percentile of 586 days; trees have 26.1 and 403 days.

**Winter drives the workload.** Winter requests range from 4,900 in the 2020-21 season to 28,300 in 2021-22, almost six times more. In 2021-22 the median time to close a winter request was 7.0 days, compared with 3.9 days in 2025-26. Across all services, the median time to close rises every winter.

**Most "open" requests are probably not real backlog.** Of the 131,813 open cases, 69.2% have been open for more than a year, and the median age is 810 days. About 78% of these old cases belong to two departments: Public Works and Water and Waste. 5,819 snow and ice requests have been open for more than a year, long after the snow melted. These are most likely jobs that were finished but never closed in the system, so the number of open cases should not be read as the real backlog. Cases open for 90 days or less (11,534) are a better measure of current work.

**Recent months look faster than they are.** Time to close only counts closed cases. In the last few months, fast cases are already closed but slow ones are still open, so recent months look better than they will once all cases close.

## Data source

[311 Requests](https://data.winnipeg.ca/Contact-Centre-311/311-Requests/u7f6-5326) from the City of Winnipeg Open Data Portal.

- Updated daily; about 18.7 million rows in total
- This project loads only **Service Requests** opened since 2019: about **3.1 million rows**
- 12 columns: case ID, interaction ID, channel, subject, reason (department), type, open date, closed date, status, neighbourhood, ward and location

Contains information licensed under the Open Government Licence – Winnipeg.

## How it works

```
Bulk CSV export -> Python extract -> Bronze  -> Silver          -> Gold          -> Power BI
(daily snapshot)   (stream, hash)    (raw,      (typed, one row    (star schema,    (4 pages)
                                     every      per case, mapped   summary tables)
                                     version)   categories)
```

- **Extract:** Python streams the portal's bulk CSV export, keeps Service Requests since 2019, and computes a hash of each row.
- **Bronze:** raw records stored as the source sent them. Only rows that are new or changed are added, so every version of a request is kept once.
- **Silver:** the latest version of each interaction with real dates (Winnipeg time), numbers and coordinates; one row per case; and rule-based categories for about 2,400 request types and 14 channels.
- **Gold:** a star schema for reports (`fact_cases` with date, service, channel and location dimensions) plus two summary tables: monthly service performance and the open backlog by age.
- **Power BI:** a four-page report on the Gold tables, saved in the repository as a template (`.pbit`) without data.

Each layer is rebuilt in one transaction, then checked with SQL queries in `sql/<layer>/checks.sql`.

## The Power BI report

| Page | Question it answers |
| --- | --- |
| Overview | How many requests, what kinds, and how the volume changes month by month |
| Time to Close | Median and 90th percentile days to close, by service group and by month |
| Open Backlog | How many cases are open, how old they are, and which departments hold them |
| Winter Services | Winter requests by season and by type, compared with the season before |

![Time to Close page](reports/screenshots/time_to_close.png)
![Open Backlog page](reports/screenshots/open_backlog.png)
![Winter Services page](reports/screenshots/winter_services.png)

## Design decisions

Each decision below came from testing the real data first. The early tests are in [`notebooks/01_data_profiling.ipynb`](notebooks/01_data_profiling.ipynb).

### Extract and Bronze

**Service Requests only.** The dataset also includes Information Requests, such as bus schedule questions. They have no location, no status and no handling time, so they don't help answer questions about city services. Filtering them out cuts the data by about 60%.

**History from 2019.** Six full years plus 2026 cover the time before, during and after COVID, and request type names are more consistent in recent years. Earlier years can be added by changing one setting.

**The bulk export instead of the query API.** My first design paged through the query API. One month took about 10 minutes and often timed out. Tests showed why:

| Method | Speed |
| --- | --- |
| Query API, sorted by `:id` | about 10 minutes per month of data |
| Query API, unsorted | about 40 rows per second |
| Bulk export filtered by `open_date` | about 24,000 rows per second |
| Bulk export filtered by `:updated_at` | about 2 rows per second |

Sorting made requests about 9 times slower, and even unsorted the query API was too slow for 3.1 million rows (about 20 hours). The bulk export is about 580 times faster, so loads use it.

**A daily snapshot with hash-based change detection.** The export cannot filter on `:updated_at` quickly, so a normal incremental load was not possible. Instead, every run downloads the full snapshot (about 3 minutes) and inserts only rows whose hash is new, with a single anti-join. The first load took about 14 minutes; a second run on the same day stored 0 rows in 3.5 minutes. This also handles a quirk of the portal: about 118,000 open requests are rewritten every day without any change, and the hash skips them.

**One hash for two formats.** The export and the API write the same values differently, for example `2019 Jul 15 07:31:00 PM` against `2019-07-15T19:31:00.000`, or coordinates with 11 decimals against 6. Bronze keeps each source's raw text, but the hash uses a canonical form of each value, so a record gets the same hash from either source.

**Every load is all or nothing.** A load runs in one transaction. If anything fails, nothing is written, the run is logged as failed in `bronze.load_log`, and the program stops with an error.

### Silver

**Interactions and cases.** One case (a problem) can have several interactions (contacts about the same problem). All interactions of a case share the same type, status and dates; only the channel and location differ, because several residents can report the same problem. Silver keeps both levels: 3,096,173 interactions and 2,955,578 cases. Each case takes its channel from the first report and counts how many times it was reported.

**Dates in Winnipeg time.** The source has no time zone. Silver reads every date as Winnipeg local time and stores it with the time zone, so days to close are real elapsed time, including across daylight saving changes.

**Placeholder locations become empty.** 262 rows have the point (-103.49, 0.00), which is the origin of the map grid the city uses, not a place in Winnipeg. Silver stores them as no location instead of a point in the wrong province.

**Categories from rules, not by hand.** There are about 2,400 request types. Instead of classifying each one, [`mappings/`](mappings/) holds ordered rules (regular expressions): 32 for service groups, 13 for winter sub-groups, 6 for request kinds and 9 for channels. 98.95% of cases fall into a specific group. The rules are plain CSV files, tested with pytest, and can be changed and re-applied in seconds with `python -m transform.run maps`. Only 57% of cases are service requests that need work in the field; the rest are account and payment questions, transfers, follow-ups, information and feedback.

**Measured before optimizing.** The first version of the interactions load took about 6 minutes. Two guesses (more memory, dropping indexes) did not help. Timing each step and `EXPLAIN ANALYZE` showed the cause: PostgreSQL inlines CTEs, so a regular expression that parsed coordinates ran several times per row. Replacing it with `split_part` brought the load down to about 3.5 minutes.

### Gold and Power BI

**A star schema for the report.** `fact_cases` has one row per case with integer keys to four dimensions (date, service, channel, location). Power BI imports it and filters through single-direction, many-to-one relationships. The close date uses a second, inactive relationship that one measure turns on with `USERELATIONSHIP`.

**Age buckets live in one place.** The backlog age (0-7 days, 8-30, 31-90, 91-365, over 1 year) is computed in `fact_cases` and reused by the `open_backlog` summary, so the report and the summary cannot disagree.

**Winter seasons, not calendar years.** A Winnipeg winter crosses New Year, so the date dimension has a `winter_season` column (for example `2025-26` for November 2025 to April 2026). The season comparison is a custom DAX measure, because built-in time intelligence only works with calendar periods.

**Status groups.** Cases are grouped as Open, Closed, or Handled at first contact (status `NA`, 30% of cases). Time to close uses Closed cases only.

**The report is saved without data.** The `.pbix` file contains the data, so only the `.pbit` template is committed. It connects to your local database when you open it.

## Tech stack

| Tool | Role |
| --- | --- |
| Python | Streams the export, loads PostgreSQL and runs the SQL builds (`requests`, `psycopg`) |
| PostgreSQL | Stores the Bronze, Silver and Gold layers (tested on PostgreSQL 18) |
| SQL | Cleaning, mapping, star schema and data quality checks |
| pytest | Unit tests for record parsing and the mapping rules |
| Power BI | Data model, DAX measures and the report |
| Airflow, Docker | Planned: daily scheduling and one-command setup |

## Run it yourself

You need Python 3.12, PostgreSQL and (for the report) Power BI Desktop.

```bash
# 1. Install the dependencies
pip install -r requirements.txt

# 2. Copy the settings file and fill in your PostgreSQL password
cp .env.example .env

# 3. Run the unit tests
python -m pytest

# 4. Load Service Requests since 2019 into Bronze (first run about 15 minutes; later runs about 4)
python -m extraction.run export

# 5. Build Silver (about 6 minutes) and Gold (about 1.5 minutes)
python -m transform.run silver
python -m transform.run gold
```

Tables are created automatically on the first run. To keep the data current, run steps 4 and 5 once a day.

To check the data, run the queries in `sql/silver/checks.sql` and `sql/gold/checks.sql` one at a time; each one says what result to expect.

To open the report, open `reports/winnipeg_311.pbit` in Power BI Desktop, connect to your PostgreSQL server (database `winnipeg_311`), and refresh.

## Roadmap

- [x] Set up the project and profile the data
- [x] Load Bronze from the bulk export, with daily change detection
- [x] Build Silver and the rule-based category mapping
- [x] Build the Gold star schema and summary tables
- [x] Build the four-page Power BI report
- [ ] One command for the daily run, with logging
- [ ] Schedule the daily run with Airflow in Docker
- [ ] Polish the report design and add a map of winter requests

## Project structure

```
winnipeg-311-pipeline/
├── extraction/    # Python: download from the portal and load Bronze
├── transform/     # Python: run the Silver and Gold builds, load the mapping rules
├── sql/
│   ├── bronze/    # Bronze tables
│   ├── silver/    # Silver tables, loads and checks
│   └── gold/      # Star schema, summary tables and checks
├── mappings/      # Rules for service groups, winter groups, request kinds and channels (CSV)
├── notebooks/     # Data profiling and API tests
├── tests/         # Unit tests (pytest)
├── reports/       # Power BI template (.pbit) and screenshots
└── docs/          # Project notes
```
