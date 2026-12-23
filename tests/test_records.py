"""Unit tests for extraction/records.py. Run with: python -m pytest"""

from extraction.records import BRONZE_COLUMNS, canonical_date, canonical_point, row_hash, to_row, to_text


def api_record(**changes):
    """One record as the query API returns it."""
    record = {
        ":id": "row-abc", ":created_at": "2021-01-05T21:17:19.842Z", ":updated_at": "2026-12-22T07:00:00.000Z",
        "case_id": "c1", "interaction_id": "101012442714", "channel_type": "Voice In",
        "subject": "Service Request", "reason": "Water and Waste", "type": "Breached Damage, Theft, Operator Standards",
        "open_date": "2019-07-15T19:31:00.000", "closed_date": "2019-07-17T08:21:00.000", "case_status": "Closed",
        "neighbourhood": "Mcmillan", "ward": "Fort Rouge - East Fort Garry",
        "geometry": {"type": "Point", "coordinates": ["-97.155994", "49.869507"]},
    }
    record.update(changes)
    return record


def export_record(**changes):
    """The same record as the bulk CSV export writes it."""
    record = {
        "case_id": "c1", "interaction_id": "101,012,442,714", "channel_type": "Voice In",
        "subject": "Service Request", "reason": "Water and Waste", "type": "Breached Damage, Theft, Operator Standards",
        "open_date": "2019 Jul 15 07:31:00 PM", "closed_date": "2019 Jul 17 08:21:00 AM", "case_status": "Closed",
        "neighbourhood": "Mcmillan", "ward": "Fort Rouge - East Fort Garry",
        "geometry": "POINT (-97.15599442996 49.869506572378)",
    }
    record.update(changes)
    return record


def column(row, name):
    return row[BRONZE_COLUMNS.index(name)]


def test_missing_column_becomes_none():
    # The API leaves out empty fields; closed_date is missing here
    record = api_record()
    del record["closed_date"]
    row = to_row(record)
    assert len(row) == len(BRONZE_COLUMNS)
    assert column(row, "closed_date") is None


def test_empty_export_value_becomes_none():
    row = to_row(export_record(closed_date="", geometry=""), source="export")
    assert column(row, "closed_date") is None
    assert column(row, "geometry") is None


def test_geometry_is_stored_as_json_text():
    assert to_text({"type": "Point", "coordinates": ["1", "2"]}) == '{"coordinates":["1","2"],"type":"Point"}'


def test_same_record_from_both_sources_has_same_hash():
    api_row = to_row(api_record(), source="api")
    export_row = to_row(export_record(), source="export")
    assert column(api_row, "row_hash") == column(export_row, "row_hash")
    assert column(export_row, "interaction_id") == "101012442714"  # thousands separators removed


def test_canonical_forms():
    assert canonical_date("2019 Jul 15 07:31:00 PM") == "2019-07-15T19:31:00"
    assert canonical_date("2019 Jul 15 12:05:00 AM") == "2019-07-15T00:05:00"
    assert canonical_date("2019-07-15T19:31:00.000") == "2019-07-15T19:31:00"
    assert canonical_point("POINT (-97.15599442996 49.869506572378)") == "-97.155994 49.869507"
    assert canonical_point('{"coordinates":["-97.155994","49.869507"],"type":"Point"}') == "-97.155994 49.869507"


def test_hash_ignores_system_fields():
    # The portal rewrites open requests every day with a new :updated_at; the hash must not change
    a = to_row(api_record())
    b = to_row(api_record(**{":updated_at": "2026-12-23T07:00:00.000Z"}))
    assert column(a, "row_hash") == column(b, "row_hash")


def test_hash_changes_when_data_changes():
    a = to_row(api_record(case_status="Open", closed_date=None))
    b = to_row(api_record())
    assert column(a, "row_hash") != column(b, "row_hash")


def test_null_and_empty_text_hash_differently():
    assert row_hash([None, "x"]) != row_hash(["", "x"])
