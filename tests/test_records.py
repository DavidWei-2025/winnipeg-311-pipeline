"""Unit tests for extraction/records.py. Run with: python -m pytest"""

from extraction.records import BRONZE_COLUMNS, row_hash, to_row, to_text


def sample_record(**changes):
    record = {
        ":id": "row-abc", ":created_at": "2021-01-05T21:17:19.842Z", ":updated_at": "2026-12-22T07:00:00.000Z",
        "case_id": "c1", "interaction_id": "101016810743", "channel_type": "Voice In",
        "subject": "Service Request", "reason": "Public Works", "type": "Snow Removal Back Lanes",
        "open_date": "2025-06-14T12:38:00.000", "case_status": "Open",
        "neighbourhood": "Old Tuxedo", "ward": "Charleswood - Tuxedo - Westwood",
        "geometry": {"type": "Point", "coordinates": ["-97.205117", "49.874452"]},
    }
    record.update(changes)
    return record


def test_missing_column_becomes_none():
    # The API leaves out empty fields; closed_date is missing here
    row = to_row(sample_record())
    assert len(row) == len(BRONZE_COLUMNS)
    assert row[BRONZE_COLUMNS.index("closed_date")] is None


def test_geometry_is_stored_as_json_text():
    assert to_text({"type": "Point", "coordinates": ["1", "2"]}) == '{"coordinates":["1","2"],"type":"Point"}'


def test_hash_ignores_system_fields():
    # The portal rewrites open requests every day with a new :updated_at; the hash must not change
    a = to_row(sample_record())
    b = to_row(sample_record(**{":updated_at": "2026-12-23T07:00:00.000Z"}))
    assert a[-1] == b[-1]


def test_hash_changes_when_data_changes():
    a = to_row(sample_record())
    b = to_row(sample_record(case_status="Closed", closed_date="2026-12-23T09:00:00.000"))
    assert a[-1] != b[-1]


def test_null_and_empty_text_hash_differently():
    assert row_hash([None, "x"]) != row_hash(["", "x"])
