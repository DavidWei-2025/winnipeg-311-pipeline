# dbt project: Silver and Gold

This folder builds the Silver and Gold layers with [dbt](https://www.getdbt.com/).
Bronze is loaded by Python (`extraction/`) and declared here as a source.

| Folder | What it holds |
| --- | --- |
| `models/sources.yml` | The Bronze tables, with tests on their keys |
| `seeds/` | The mapping rules (CSV), loaded by `dbt seed` |
| `models/silver/` | Interactions, cases, and the result of the mapping rules |
| `models/gold/` | The star schema (`fact_cases` and four dimensions) and two summary tables for Power BI |
| `tests/` | Data tests written as SQL: each query returns the rows that break a rule, so a test passes when it returns no rows |
| `analyses/` | Queries to look at the results; dbt compiles them to `target/compiled/` but does not run them |

dbt works out the build order from `ref()` and `source()`, and runs each model's tests right
after it. If a test fails, the models that depend on it are skipped.

The connection comes from the same environment variables as the Python code
(`POSTGRES_HOST`, `POSTGRES_PORT`, `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`).

## Run it

From this folder, with the variables from `.env` loaded (`. ..\scripts\load_env.ps1` in PowerShell):

```bash
dbt debug    # check the connection
dbt build    # load the seeds, build every model and run every test, in order
```

The dimension keys are numbered on every build, so rebuild `fact_cases` whenever a dimension
is rebuilt: `dbt build` does, and so does `dbt build --select dim_service+`.

During the move from `sql/` to dbt, models are built in the schemas `dbt_silver` and `dbt_gold`,
so they can be compared with the tables built by `transform/run.py`.
