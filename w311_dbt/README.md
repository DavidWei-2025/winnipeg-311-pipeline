# dbt project: Silver and Gold

This folder builds the Silver and Gold layers with [dbt](https://www.getdbt.com/).
Bronze is loaded by Python (`extraction/`) and declared here as a source.

| Folder | What it holds |
| --- | --- |
| `models/sources.yml` | The Bronze tables, with tests on their keys |
| `models/silver/` | Silver models and their tests |
| `tests/` | Data tests written as SQL: each query returns the rows that break a rule, so a test passes when it returns no rows |

The connection comes from the same environment variables as the Python code
(`POSTGRES_HOST`, `POSTGRES_PORT`, `POSTGRES_DB`, `POSTGRES_USER`, `POSTGRES_PASSWORD`).

## Run it

From this folder, with the variables from `.env` loaded:

```bash
dbt debug    # check the connection
dbt build    # build every model and run every test, in order
```

During the move from `sql/` to dbt, models are built in the schemas `dbt_silver` and `dbt_gold`,
so they can be compared with the tables built by `transform/run.py`.
