# Winnipeg 311 Pipeline

A daily data pipeline that loads City of Winnipeg 311 service requests, cleans them, and turns them into reports on how quickly city services respond, with a focus on winter services such as snow clearing.

> **Status:** In progress (started December 2026). See the [roadmap](#roadmap) below.

## Why I'm building this

I'm a Data Science and Machine Learning student at RRC Polytech in Winnipeg. I wanted a project that works like a real data pipeline: real data that changes every day, layered storage, data quality tests, scheduled runs and clear documentation.

I also wanted it to answer questions people in Winnipeg care about, especially in winter:

1. How many service requests does the city receive each day, and how big are the winter peaks?
2. Which neighbourhoods and wards send the most snow clearing requests, and how long do those requests take to close?
3. Which departments and request types take the longest to close, and how many requests are still open?
4. How has the way people contact 311 (phone, app, online) changed since 2019?

## Data source

[311 Requests](https://data.winnipeg.ca/Contact-Centre-311/311-Requests/u7f6-5326) from the City of Winnipeg Open Data Portal.

- Updated daily
- About 18.7 million rows in total; this project loads only **Service Requests** (about 7.3 million rows since 2008, about 3.1 million since 2019)
- 12 columns: case ID, interaction ID, channel, subject, reason (department), type, open date, closed date, status, neighbourhood, ward and location

Contains information licensed under the Open Government Licence – Winnipeg.

## How it will work

```
311 Requests API  ->  Python extract  ->  Bronze  ->  Silver  ->  Gold  ->  Power BI
                                         (raw)     (clean)    (reports)
```

- **Extract:** Python pulls Service Requests from the API. A one-time backfill loads one year at a time from 2019; after that, a daily run pulls only new and changed requests.
- **Bronze:** raw records stored exactly as received, plus the load time.
- **Silver:** one clean row per case. Dates become real timestamps, "NA" becomes NULL, location is split into longitude and latitude, and each raw request type is mapped to a standard category, priority and time of day.
- **Gold:** small report tables for daily trends, winter services by area, service performance and contact channels.
- **Power BI:** a four-page report built on the Gold tables.

## Design decisions (so far)

**Service Requests only.** The dataset also includes Information Requests, such as bus schedule questions. They have no location, no status and no handling time, so they don't help answer questions about city services. Filtering them out in the API call cuts the data by about 60%.

**History from 2019.** Six full years plus 2026 cover the time before, during and after COVID, and request type names are more consistent in recent years. Earlier years can be added later by changing the start year.

**Incremental loads with upsert.** Old requests keep changing: they get closed, and their status updates. Only appending new rows would leave outdated records, so each daily run updates existing cases by case ID and inserts new ones.

**A mapping table for request types.** The same problem has different names over the years (for example "Pothole May 16 Priority 3 Reg", "Pothole P3_vof" and "Pothole Repair - P3"), and names also hide priority and time of day. A mapping table groups them so year-over-year comparisons are correct.

## Tech stack

| Tool | Role |
| --- | --- |
| Python | Calls the API and loads data into PostgreSQL |
| PostgreSQL | Stores the Bronze, Silver and Gold layers |
| SQL | Cleaning and report tables |
| Power BI | Reports |
| dbt, Airflow, Docker | Planned: transformations with tests, daily scheduling, one-command setup |

## Roadmap

- [ ] Set up the project and profile the data
- [ ] Extract from the API and backfill Bronze (2019 to today)
- [ ] Build Silver and the request type mapping
- [ ] Build Gold tables and the Power BI report
- [ ] Add dbt, Airflow and Docker
- [ ] Finish documentation and setup steps

## Project structure

```
winnipeg-311-pipeline/
├── extraction/    # Python: API calls and loading into Bronze
├── sql/           # Silver and Gold SQL (later moved to dbt)
├── mappings/      # Request type mapping (CSV)
├── notebooks/     # Data exploration
├── reports/       # Power BI report and screenshots
└── docs/          # Architecture diagram and project notes
```
