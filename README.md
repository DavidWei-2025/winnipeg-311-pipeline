# Winnipeg 311 Pipeline

A daily data pipeline that loads City of Winnipeg 311 service requests, cleans and tests them with dbt, and turns them into a Power BI report on how quickly city services respond, with a focus on winter services such as snow clearing.

> **Status:** One command (`python -m pipeline.run`) loads the latest data, builds the Silver and Gold layers with dbt and runs 94 data tests. The four-page Power BI report reads the Gold tables. Airflow, running in Docker, runs the pipeline every evening at 21:00. See the [roadmap](#roadmap).

![Overview page of the Power BI report](reports/screenshots/1_overview.png)

## Why I'm building this

I'm a Data Science and Machine Learning student at RRC Polytech in Winnipeg. I wanted a project that works like a real data pipeline: real data that changes every day, layered storage, transformations in dbt, data quality tests and clear documentation.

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
                 Python (extract, load)        dbt (transform, test)
Bulk CSV export -> stream, hash -> Bronze  -> Silver          -> Gold          -> Power BI
(daily snapshot)                   (raw,      (typed, one row    (star schema,    (4 pages)
                                   every      per case, mapped   summary tables)
                                   version)   categories)
```

- **Extract and load (Python):** streams the portal's bulk CSV export, keeps Service Requests since 2019, computes a hash of each row and adds only new or changed rows to Bronze. Every version of a request is kept once.
- **Silver (dbt):** the latest version of each interaction with real dates (Winnipeg time), numbers and coordinates; one row per case; and rule-based categories for about 2,400 request types and 14 channels.
- **Gold (dbt):** a star schema for reports (`fact_cases` with date, service, channel and location dimensions) plus two summary tables: monthly service performance and the open backlog by age.
- **Tests (dbt):** 94 data tests run after each model is built. If a test fails, the models that depend on it are skipped, so Power BI never reads tables built on bad data.
- **Power BI:** a four-page report on the Gold tables, saved in the repository as a template (`.pbit`) without data.

![Pipeline layers from the source to Power BI, with the dbt tests on each layer](docs/pipeline_flow.png)

The same flow as dbt draws it, table by table, is in the [lineage graph](docs/lineage.png).

**Orchestration (Airflow):** the DAG `winnipeg_311_daily` runs the two steps as two tasks, `export_to_bronze` then `dbt_build`, every evening at 21:00. Each task has its own status, duration and log, so a failure shows which step broke and only that step needs to run again.

![Three successful runs of the Airflow DAG, with the dbt build log](docs/airflow_run.png)

Without Airflow, `python -m pipeline.run` runs the same two steps in order, logs each step and its time to `logs/`, and stops with an error code if either step fails.

## The Power BI report

| Page | Question it answers |
| --- | --- |
| Overview | How many requests, what kinds, and how the volume changes month by month |
| Time to Close | Median and 90th percentile days to close, by service group and by month |
| Open Backlog | How many cases are open, how old they are, and which departments hold them |
| Winter Services | Winter requests by season and by type, compared with the season before |

![Time to Close page](reports/screenshots/2_time_to_close.png)
![Open Backlog page](reports/screenshots/3_open_backlog.png)
![Winter Services page](reports/screenshots/4_winter_services.png)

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

**A daily snapshot with hash-based change detection.** The export cannot filter on `:updated_at` quickly, so a normal incremental load was not possible. Instead, every run downloads the full snapshot (usually 3 to 4 minutes, longer when the portal is slow) and inserts only rows whose hash is new, with a single anti-join. The first load took about 14 minutes; a second run on the same day stored 0 rows in 3.5 minutes. This also handles a quirk of the portal: about 118,000 open requests are rewritten every day without any change, and the hash skips them.

**One hash for two formats.** The export and the API write the same values differently, for example `2019 Jul 15 07:31:00 PM` against `2019-07-15T19:31:00.000`, or coordinates with 11 decimals against 6. Bronze keeps each source's raw text, but the hash uses a canonical form of each value, so a record gets the same hash from either source.

**Every load is all or nothing.** A load runs in one transaction. If anything fails, nothing is written, the run is logged as failed in `bronze.load_log`, and the program stops with an error.

### Silver

**Interactions and cases.** One case (a problem) can have several interactions (contacts about the same problem). All interactions of a case share the same type, status and dates; only the channel and location differ, because several residents can report the same problem. Silver keeps both levels: 3,096,173 interactions and 2,955,578 cases. Each case takes its channel from the first report and counts how many times it was reported.

**Dates in Winnipeg time.** The source has no time zone. Silver reads every date as Winnipeg local time and stores it with the time zone, so days to close are real elapsed time, including across daylight saving changes.

**Placeholder locations become empty.** 262 rows have the point (-103.49, 0.00), which is the origin of the map grid the city uses, not a place in Winnipeg. Silver stores them as no location instead of a point in the wrong province.

**Categories from rules, not by hand.** There are about 2,400 request types. Instead of classifying each one, [`w311_dbt/seeds/`](w311_dbt/seeds/) holds ordered rules (regular expressions): 32 for service groups, 13 for winter sub-groups, 6 for request kinds and 9 for channels. 98.95% of cases fall into a specific group. The rules are plain CSV files that dbt loads as seeds. pytest checks that every pattern is valid and matches the examples it should, and a dbt test warns if more than 2% of cases fall through to the catch-all rule. Only 57% of cases are service requests that need work in the field; the rest are account and payment questions, transfers, follow-ups, information and feedback.

**Measured before optimizing.** The first version of the interactions load took about 6 minutes. Two guesses (more memory, dropping indexes) did not help. Timing each step and `EXPLAIN ANALYZE` showed the cause: PostgreSQL inlines CTEs, so a regular expression that parsed coordinates ran several times per row. Replacing it with `split_part` brought the load down to about 3.5 minutes.

### dbt

**Python for extract and load, dbt for transform.** dbt cannot download data, and Python is a poor place for SQL transformations. So Python loads Bronze, and dbt owns everything after it. Bronze is declared as a dbt source, and models refer to each other with `ref()`, so dbt knows the build order and draws the lineage graph.

**The move to dbt was checked against the old build.** Silver and Gold were first built with hand-written SQL run by Python. I rebuilt them in dbt in a separate schema and compared every table with the old one in both directions (`EXCEPT`). All tables matched row for row. The only differences were 3 cases whose age moved from 7.00 to 7.01 days because the two builds ran about 8 minutes apart. The comparison also found a hidden bug in both versions: a case with an empty type or channel matched no rule and silently dropped out of `fact_cases`. The real data has no such cases yet, but the catch-all rule now also matches empty values, and a test checks that every case reaches the fact table.

**Tests that check the data, not only the code.** The 94 tests cover:

- keys: `unique` and `not_null` on every table key, and `relationships` from `fact_cases` to each dimension;
- values: `accepted_values` for status groups and age buckets;
- business rules (13 custom SQL tests): one row per interaction, every interaction counted in its case, all interactions of a case agree on type and status, every case reaches `fact_cases`, the monthly summary adds up to the fact table, and only open cases have an age bucket;
- source data: no duplicate rows within one load in Bronze.

Two tests are warnings rather than errors (the share of cases in the catch-all group, and unknown channels), because they call for a rule change, not a stopped pipeline.

**Two targets.** `dev` builds into `dbt_silver` and `dbt_gold`, so a change can be tested without touching the tables Power BI reads. `prod` builds `silver` and `gold`. A small macro (`generate_schema_name`) sets the schema names. The database password comes from `.env`, not from `profiles.yml`.

### Airflow

**One machine, so the LocalExecutor.** The official Docker Compose setup uses Celery, Redis and separate workers. With one daily DAG on one computer, the LocalExecutor runs the tasks inside the scheduler, which removes three services and keeps the setup to Airflow's own PostgreSQL, the scheduler, the DAG processor and the API server.

**dbt in its own virtual environment.** Airflow and dbt pin many of the same libraries at different versions. The image installs dbt in a separate virtual environment (`/home/airflow/dbt-venv`), so neither can break the other, and the DAG calls that dbt by its full path.

**The code is mounted, not copied.** The project folder is mounted into the containers, so a change to a dbt model or the extraction code is used by the next run without rebuilding the image. Only a change to the Dockerfile or its requirements needs `docker compose build`.

**The data stays outside Docker.** The 311 database runs on the host, where Power BI also reads it. The containers reach it through `host.docker.internal`; everything else comes from the same `.env` file the rest of the project uses.

**No catch-up runs.** Each run downloads a full snapshot, so a missed day needs no special run: the next run brings everything up to date. The DAG uses `catchup=False` and `max_active_runs=1`, and because every step is idempotent, an extra run only costs time.

**Retry the download, not the tests.** The portal sometimes times out, so `export_to_bronze` retries once after 10 minutes. `dbt_build` does not retry: a failed data test needs a person to look at the data, and running it again would give the same result.

### Gold and Power BI

**A star schema for the report.** `fact_cases` has one row per case with integer keys to four dimensions (date, service, channel, location). Power BI imports it and filters through single-direction, many-to-one relationships. The close date uses a second, inactive relationship that one measure turns on with `USERELATIONSHIP`.

**Age buckets live in one place.** The backlog age (0-7 days, 8-30, 31-90, 91-365, over 1 year) is computed in `fact_cases` and reused by the `open_backlog` summary, so the report and the summary cannot disagree.

**Winter seasons, not calendar years.** A Winnipeg winter crosses New Year, so the date dimension has a `winter_season` column (for example `2025-26` for November 2025 to April 2026). The season comparison is a custom DAX measure, because built-in time intelligence only works with calendar periods.

**Status groups.** Cases are grouped as Open, Closed, or Handled at first contact (status `NA`, 30% of cases). Time to close uses Closed cases only.

**The report is saved without data.** The `.pbix` file contains the data, so only the `.pbit` template is committed. It connects to your local database when you open it.

## Tech stack

| Tool | Role |
| --- | --- |
| Python | Streams the export, loads Bronze and runs the whole pipeline (`requests`, `psycopg`) |
| dbt Core | Builds and tests Silver and Gold (`dbt-core` 1.12, `dbt-postgres`) |
| PostgreSQL | Stores the Bronze, Silver and Gold layers (tested on PostgreSQL 18) |
| SQL | Cleaning, mapping and the star schema, written as dbt models |
| pytest | Unit tests for record parsing and the mapping rules |
| Power BI | Data model, DAX measures and the report |
| Airflow 3 | Runs the daily DAG: `export_to_bronze`, then `dbt_build` (LocalExecutor) |
| Docker | Runs Airflow and its metadata database with Docker Compose |

## Run it yourself

You need Python 3.12, PostgreSQL and (for the report) Power BI Desktop.

```bash
# 1. Install the dependencies
pip install -r requirements.txt

# 2. Copy the settings file and fill in your PostgreSQL password
cp .env.example .env

# 3. Run the unit tests
python -m pytest

# 4. Run the pipeline: load Bronze, then build and test Silver and Gold with dbt
#    (first run about 25 minutes; later runs about 12 to 20, depending on the portal)
python -m pipeline.run
```

Tables are created automatically on the first run. Each run writes a log to `logs/pipeline_<date>.log`.

Other options:

```bash
python -m pipeline.run --skip-export      # rebuild Silver and Gold from the current Bronze
python -m pipeline.run --target dev       # build into dbt_silver and dbt_gold to test a change
```

You can also run dbt directly from the `w311_dbt` folder (for example `dbt build --select fact_cases`). dbt reads the connection settings from environment variables; on Windows, load them from `.env` with `. .\scripts\load_env.ps1`.

To open the report, open `reports/winnipeg_311.pbit` in Power BI Desktop, connect to your PostgreSQL server (database `winnipeg_311`), and refresh.

### Run it every day with Airflow

You also need Docker Desktop. From the `airflow` folder:

```bash
# 1. Copy the settings file and fill in two random secrets
#    (create each with: python -c "import secrets; print(secrets.token_urlsafe(32))")
cp .env.example .env

# 2. Build the image (Airflow 3.4 plus the extraction packages and dbt) and start Airflow
docker compose build
docker compose up -d
```

Open http://localhost:8080 (local only, no login), and turn on the `winnipeg_311_daily` DAG. It runs every evening at 21:00; the ▷ button runs it now. The 311 database settings come from the project's `.env`, and the containers reach PostgreSQL on your computer through `host.docker.internal`. Stop Airflow with `docker compose down`.

### Or with Windows Task Scheduler

Without Docker, Windows can run the pipeline every day instead:

```powershell
.\scripts\register_daily_task.ps1              # every day at 08:00; use -At 06:30 for another time
Start-ScheduledTask -TaskName "Winnipeg 311 pipeline"   # run it now
```

The task runs `scripts/run_pipeline.bat`, which activates the conda environment (set your Anaconda folder at the top of the file) and appends everything printed, including the dbt output, to `logs/task_output.log`. If the computer is off at the scheduled time, the task runs as soon as it is back on.

## Roadmap

- [x] Set up the project and profile the data
- [x] Load Bronze from the bulk export, with daily change detection
- [x] Build Silver and the rule-based category mapping
- [x] Build the Gold star schema and summary tables
- [x] Build the four-page Power BI report
- [x] Move Silver and Gold to dbt, with 94 data tests
- [x] One command for the daily run, with logging
- [x] Schedule the daily run with Windows Task Scheduler
- [x] Run the daily schedule with Airflow in Docker
- [ ] Send an email when a run fails
- [ ] Polish the report design and add a map of winter requests

## Project structure

```
winnipeg-311-pipeline/
├── airflow/       # Airflow in Docker: Dockerfile, docker-compose.yaml and the daily DAG
├── pipeline/      # Python: one command for the daily run (export, then dbt build)
├── extraction/    # Python: download from the portal and load Bronze
├── sql/bronze/    # Bronze tables
├── w311_dbt/      # dbt project for Silver and Gold
│   ├── models/    # silver/ and gold/ models, sources and column tests
│   ├── seeds/     # Rules for service groups, winter groups, request kinds and channels (CSV)
│   ├── tests/     # Custom data tests (SQL)
│   ├── macros/    # Schema names for the dev and prod targets
│   └── analyses/  # Queries behind the findings in this README
├── transform/     # Python: read the mapping rules for the unit tests
├── scripts/       # Windows scheduled task, and loading .env into PowerShell
├── notebooks/     # Data profiling and API tests
├── tests/         # Unit tests (pytest)
├── reports/       # Power BI template (.pbit) and screenshots
└── docs/          # Project notes
```
