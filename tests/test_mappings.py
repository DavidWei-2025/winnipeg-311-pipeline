"""Check the mapping rule files and a few known results."""

import re

import pytest

from transform.mappings import RULE_FILES, read_rules


def first_match(rules, text, reason=""):
    """Return the first rule (lowest priority) that matches, as the SQL in 004_build_maps.sql does."""
    for rule in sorted(rules, key=lambda r: int(r["priority"])):
        if rule.get("reason") and rule["reason"] != reason:
            continue
        if re.search(rule["pattern"], text, re.IGNORECASE):
            return rule


@pytest.mark.parametrize("file_name", RULE_FILES)
def test_rule_files_are_valid(file_name):
    # read_rules raises an error for a duplicate priority, a bad pattern or a missing catch-all
    assert read_rules(file_name)


@pytest.mark.parametrize("reason, type_name, group", [
    ("Public Works", "Snow Removal Back Lane", "Snow and ice"),
    ("Public Works", "Pothole P3", "Roads and sidewalks"),
    ("Public Works", "Tree Damaged Vehicle, Snow Clearing, Vandalism", "Trees, forestry and pests"),
    ("Water and Waste", "Missed Garbage Collection Deficiency", "Garbage and recycling"),
    ("Water and Waste", "UBC - Meter Reading Error", "Utility billing"),
    ("Water and Waste", "No Water", "Water and sewer"),
    ("Community Services", "Housing Complaint - Long Grass/Weeds", "By-law and housing"),
    ("Community Services", "Processed a Casual Ice Booking", "Recreation, pools and libraries"),
    ("Parking Authority", "Parking Infraction Report", "Parking and vehicles for hire"),
    ("Public Works", "Parked Vehicles Impeding Snow & Ice Control Op's", "Snow and ice"),
])
def test_service_group(reason, type_name, group):
    assert first_match(read_rules("type_rules.csv"), type_name, reason)["service_group"] == group


@pytest.mark.parametrize("type_name, kind", [
    ("Follow up- SLA breached", "Follow-up"),
    ("Transferred to the Utility Billing Centre", "Transfer"),
    ("Water Billing Inquiry (T & T)", "Transfer"),
    ("Parking Ticket Payment", "Account, payment or booking"),
    ("Water Information Request", "Information"),
    ("Request for Bulky Pick Up - 10 Items", "Service request"),
])
def test_request_kind(type_name, kind):
    assert first_match(read_rules("kind_rules.csv"), type_name)["request_kind"] == kind


@pytest.mark.parametrize("type_name, group", [
    ("Catch Basin Frozen - Back Lane", "Frozen catch basins and culverts"),
    ("Snow Removal Back Lanes", "Back lanes"),
    ("Snow Remova Street", "Streets"),  # typo in the source data
    ("Sanding Request Sidewalk P2", "Sidewalks and pathways"),
])
def test_winter_group(type_name, group):
    assert first_match(read_rules("winter_rules.csv"), type_name)["winter_group"] == group


@pytest.mark.parametrize("channel, group", [
    ("Voice In", "Phone"), ("e-mail In", "Email"), ("VOF", "Online form"),
    ("Face2Face", "In person"), ("Something new", "Unknown"),
])
def test_channel_group(channel, group):
    assert first_match(read_rules("channel_rules.csv"), channel)["channel_group"] == group
