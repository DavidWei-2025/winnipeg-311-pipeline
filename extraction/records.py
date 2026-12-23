"""Turn API records into rows for bronze.service_requests_raw."""

import hashlib
import json

# The 12 dataset columns, in a fixed order. The API leaves out empty fields,
# so a fixed list makes sure every row has every column (missing ones become NULL).
DATA_COLUMNS = [
    "case_id", "interaction_id", "channel_type", "subject", "reason", "type",
    "open_date", "closed_date", "case_status", "neighbourhood", "ward", "geometry",
]

# Portal system fields and the Bronze column each one is stored in
SYSTEM_COLUMNS = {
    ":id": "source_row_id",
    ":created_at": "source_created_at",
    ":updated_at": "source_updated_at",
}

# The $select sent to the API
API_SELECT = ", ".join([*SYSTEM_COLUMNS, *DATA_COLUMNS])

# Bronze columns filled from each record, in the same order as to_row() returns them
BRONZE_COLUMNS = [*SYSTEM_COLUMNS.values(), *DATA_COLUMNS, "row_hash"]

_NULL = "\x00"  # stands for a missing value inside the hash, so NULL and "" hash differently
_SEP = "\x1f"   # separates columns inside the hash


def to_text(value) -> str | None:
    """Store every value as text. GeoJSON objects become compact JSON text."""
    if value is None:
        return None
    if isinstance(value, (dict, list)):
        return json.dumps(value, separators=(",", ":"), sort_keys=True)
    return str(value)


def row_hash(data_values: list[str | None]) -> str:
    """MD5 of the 12 dataset columns. Two versions with the same values get the same hash."""
    joined = _SEP.join(_NULL if v is None else v for v in data_values)
    return hashlib.md5(joined.encode("utf-8")).hexdigest()


def to_row(record: dict) -> list[str | None]:
    """Turn one API record into a Bronze row (see BRONZE_COLUMNS for the order)."""
    system_values = [to_text(record.get(field)) for field in SYSTEM_COLUMNS]
    data_values = [to_text(record.get(column)) for column in DATA_COLUMNS]
    return [*system_values, *data_values, row_hash(data_values)]
