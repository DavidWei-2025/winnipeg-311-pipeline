# Mapping rules

The 311 data has about 2,400 request types and 14 channels. Instead of classifying
each one by hand, these files hold **rules**. They are dbt seeds: `dbt seed` loads
them into the database, and the models `type_map` and `channel_map` apply them to every
type and channel in Silver. After editing a file, `dbt build --select type_rules+`
(or the file you changed) reloads it and rebuilds everything that depends on it.

| File | What it decides |
|---|---|
| `type_rules.csv` | Service group (for example *Garbage and recycling*) and whether the type is a winter service |
| `winter_rules.csv` | Winter sub-group (for example *Sidewalks and pathways*) for winter types only |
| `kind_rules.csv` | Request kind: service request, information, transfer, follow-up, account/payment/booking, feedback |
| `channel_rules.csv` | Channel group (Phone, Email, Online form, ...) |

How a rule works:

- `pattern` is a case-insensitive regular expression matched against the type (or channel) name.
- For each value, the matching rule with the **lowest priority number wins**. Put specific rules before general ones.
- In `type_rules.csv`, a `reason` (department) limits the rule to that department; an empty `reason` means any department.
- The last rule in each file is `.` (matches everything), so every value gets a result. Rules whose group starts with "Other" are fallbacks; the test `assert_mapping_fallback_share` warns when they hold more than 2% of cases.
- Avoid `\b` (word boundary): Python and PostgreSQL read it differently. The tests in `tests/test_mappings.py` check the rules with Python; dbt applies them in PostgreSQL.

Notes:

- `VOF` and `WAP` are mapped to *Online form* based on profiling (VOF types arrive mostly from VOF and voice channels); what the letters stand for is not documented.
- *Snow and ice* covers road, sidewalk and drainage services caused by winter. Arena ice bookings and rinks are recreation, not winter services.
