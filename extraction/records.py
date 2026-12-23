"""Turn API and bulk-export records into rows for bronze.service_requests_raw.

The two sources write the same values differently, for example:

    field           API (JSON)                    Bulk export (CSV)
    interaction_id  101012442714                  101,012,442,714
    open_date       2019-07-15T19:31:00.000       2019 Jul 15 07:31:00 PM
    geometry        GeoJSON, 6 decimals           POINT (-97.15599442996 49.869506572378)
    empty value     field left out                empty text

Bronze keeps the raw text from each source. The row hash, which decides whether a
row is new or changed, is computed on a canonical form of each value, so the same
record gets the same hash from either source.
"""

import hashlib
import json
import re
from datetime import datetime

# The 12 dataset columns, in a fixed order. The API leaves out empty fields,
# so a fixed list makes sure every row has every column (missing ones become NULL).
DATA_COLUMNS = [
    "case_id", "interaction_id", "channel_type", "subject", "reason", "type",
    "open_date", "closed_date", "case_status", "neighbourhood", "ward", "geometry",
]

# Portal system fields (API only) and the Bronze column each one is stored in
SYSTEM_COLUMNS = {
    ":id": "source_row_id",
    ":created_at": "source_created_at",
    ":updated_at": "source_updated_at",
}

# The $select sent to the API
API_SELECT = ", ".join([*SYSTEM_COLUMNS, *DATA_COLUMNS])

# Bronze columns filled from each record, in the same order as to_row() returns them
BRONZE_COLUMNS = ["source", *SYSTEM_COLUMNS.values(), *DATA_COLUMNS, "row_hash"]

# Bulk-export header names -> API field names ("Case ID" -> "case_id")
EXPORT_HEADERS = {
    "Case ID": "case_id", "Interaction ID": "interaction_id", "Channel Type": "channel_type",
    "Subject": "subject", "Reason": "reason", "Type": "type",
    "Open Date": "open_date", "Closed Date": "closed_date", "Case Status": "case_status",
    "Neighbourhood": "neighbourhood", "Ward": "ward", "Geometry": "geometry",
}

_NULL = "\x00"  # stands for a missing value inside the hash
_SEP = "\x1f"   # separates columns inside the hash
_POINT = re.compile(r"POINT\s*\(\s*(-?[\d.]+)\s+(-?[\d.]+)\s*\)", re.IGNORECASE)


def to_text(value) -> str | None:
    """Store every value as text. GeoJSON objects become compact JSON text; empty text becomes NULL."""
    if value is None:
        return None
    if isinstance(value, (dict, list)):
        return json.dumps(value, separators=(",", ":"), sort_keys=True)
    text = str(value)
    return text if text.strip() else None


def canonical_date(text: str) -> str:
    """'2019-07-15T19:31:00.000' or '2019 Jul 15 07:31:00 PM' -> '2019-07-15T19:31:00'."""
    if "T" in text:
        return text[:19]
    return datetime.strptime(text, "%Y %b %d %I:%M:%S %p").strftime("%Y-%m-%dT%H:%M:%S")


def canonical_point(text: str) -> str:
    """GeoJSON text or 'POINT (lon lat)' -> 'lon lat' with 6 decimals."""
    if text.startswith("{"):
        lon, lat = json.loads(text)["coordinates"][:2]
    else:
        match = _POINT.search(text)
        if not match:
            return text.strip()
        lon, lat = match.groups()
    return f"{float(lon):.6f} {float(lat):.6f}"


def canonical(column: str, text: str | None) -> str | None:
    """The form of a value used for the row hash, the same for both sources."""
    if text is None:
        return None
    if column in ("open_date", "closed_date"):
        return canonical_date(text)
    if column == "geometry":
        return canonical_point(text)
    return text.strip()


def row_hash(canonical_values: list[str | None]) -> str:
    """MD5 of the 12 dataset columns in canonical form."""
    joined = _SEP.join(_NULL if v is None else v for v in canonical_values)
    return hashlib.md5(joined.encode("utf-8")).hexdigest()


def to_row(record: dict, source: str = "api") -> list[str | None]:
    """Turn one record (API field names) into a Bronze row (see BRONZE_COLUMNS for the order)."""
    system_values = [to_text(record.get(field)) for field in SYSTEM_COLUMNS]
    data_values = [to_text(record.get(column)) for column in DATA_COLUMNS]

    # interaction_id is part of the unique key, so both sources must store it the same way
    i = DATA_COLUMNS.index("interaction_id")
    if data_values[i] is not None:
        data_values[i] = data_values[i].replace(",", "")

    hashed = [canonical(column, value) for column, value in zip(DATA_COLUMNS, data_values)]
    return [source, *system_values, *data_values, row_hash(hashed)]
