# Winnipeg 311 Pipeline

A daily data pipeline that loads City of Winnipeg 311 service requests, cleans them, and turns them into reports on how quickly city services respond, with a focus on winter services such as snow clearing.

> **Status:** In progress. Data profiling and the Bronze load are done; cleaning (Silver) is next. See the [roadmap](#roadmap).

## Why I'm building this

I'm a Data Science and Machine Learning student at RRC Polytech in Winnipeg. I wanted a project that works like a real data pipeline: real data that changes every day, layered storage, data quality tests, scheduled runs and clear documentation.

I also wanted it to answer questions people in Winnipeg care about, especially in winter:

1. How many service requests does the city receive each day, and how big are the winter peaks?
2. Which neighbourhoods and wards send the most snow clearing requests, and how long do those requests take to close?
3. Which departments and request types take the longest to close, and how many requests are still open?
4. How has the way people contact 311 (phone, app, online) changed since 2019?

## Data source

[311 Requests](https://data.winnipeg.ca/Contact-Centre-311/311-Requests/u7f6-5326) from the City of Winnipeg Open Data Portal.

- Updated daily; about 18.7 million rows in total
- This project loads only **Service Requests** opened since 2019: about **3.1 million rows**
- 12 columns: case ID, interaction ID, channel, subject, reason (department), type, open date, closed date, status, neighbourhood, ward and location

Contains information licensed under the Open Government Licence – Winnipeg.

## How it works

```
Bulk CSV export  ->  Python extract  ->  Bronze  ->  Silver  ->  Gold  ->  Power BI
(daily snapshot)     (stream, hash)      (raw)       (clean)     (reports)
```

- **Extract:** Python streams the portal's bulk CSV export, keeps Service Requests since 2019, and computes a hash of each row.
- **Bronze:** raw records stored as the source sent them. Only rows that are new or changed are added, so every version of a request is kept once.
- **Silver** (next): one clean row per case, with real dates, coordinates, and standard categories for request types.
- **Gold** (planned): small report tables for daily trends, winter services by area, service performance and contact channels.
- **Power BI** (planned): a four-page report built on the Gold tables.

## Design decisions

Each decision below came from testing the real data first. The tests are in [`notebooks/01_data_profiling.ipynb`](notebooks/01_data_profiling.ipynb).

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

**Rows, interactions and cases.** One case (a problem) can have several interactions (contacts about it): in 2025, 1.7% of rows were extra interactions for a case already reported. Bronze keeps every interaction; Silver will keep one row per case and count its interactions.

**Every load is all or nothing.** A load runs in one transaction. If anything fails, nothing is written, the run is logged as failed in `bronze.load_log`, and the program stops with an error.

## Tech stack

| Tool | Role |
| --- | --- |
| Python | Streams the export and loads PostgreSQL (`requests`, `psycopg`) |
| PostgreSQL | Stores the Bronze, Silver and Gold layers |
| pytest | Unit tests for the parts that turn source records into rows |
| SQL | Cleaning and report tables |
| Power BI | Reports |
| dbt, Airflow, Docker | Planned: transformations with tests, daily scheduling, one-command setup |

## Run it yourself

You need Python 3.12 and PostgreSQL.

```bash
# 1. Install the dependencies
pip install -r requirements.txt

# 2. Copy the settings file and fill in your PostgreSQL password
cp .env.example .env

# 3. Run the unit tests
python -m pytest

# 4. Load Service Requests since 2019 into Bronze (first run about 15 minutes; later runs about 4)
python -m extraction.run export
```

The Bronze tables are created automatically on the first run. Run the same `export` command once a day to pick up new and changed requests.

## Roadmap

- [x] Set up the project and profile the data
- [x] Load Bronze from the bulk export, with daily change detection
- [ ] Build Silver and the request type mapping
- [ ] Build Gold tables and the Power BI report
- [ ] Add dbt, Airflow and Docker
- [ ] Finish documentation

## Project structure

```
winnipeg-311-pipeline/
├── extraction/    # Python: download from the portal and load Bronze
├── sql/           # Table definitions (Bronze now; Silver and Gold next)
├── mappings/      # Request type mapping (CSV)
├── notebooks/     # Data profiling and API tests
├── tests/         # Unit tests (pytest)
├── reports/       # Power BI report and screenshots
└── docs/          # Architecture diagram and project notes
```
