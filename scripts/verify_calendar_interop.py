"""Parse both runnable calendar exports with an independent RFC 5545 consumer."""
from datetime import date, datetime, time, timedelta, timezone
from pathlib import Path
import subprocess

from icalendar import Calendar


ROOT = Path(__file__).resolve().parents[1]
OFFSETS = (7, 1, 0)
UTC_ALERT = time(1, tzinfo=timezone.utc)


def run_cli(target, *arguments):
    result = subprocess.run(
        ["moon", "run", "--target", target, "cmd/main", "--", *arguments],
        cwd=ROOT, capture_output=True, timeout=90,
    )
    assert result.returncode == 0, (target, arguments, (result.stderr or result.stdout).decode("utf-8"))
    return result.stdout


def check_export(as_of, window, expected_dates):
    args = ("calendar", as_of, "--days", str(window), "--alarm-days", ",".join(map(str, OFFSETS)))
    raw = run_cli("native", *args)
    assert raw == run_cli("js", *args), args
    if not expected_dates:
        assert raw == b"", args
        return 0
    assert all(len(line) <= 75 for line in raw.split(b"\r\n")), args
    calendar = Calendar.from_ical(raw)
    assert calendar["VERSION"] == "2.0" and not calendar.errors
    events = calendar.walk("VEVENT")
    expected = [date.fromisoformat(value) for value in expected_dates.split()]
    assert [event.decoded("DTSTART") for event in events] == expected
    assert len({str(event["UID"]) for event in events}) == len(expected)
    alarms = 0
    for event, day in zip(events, expected, strict=True):
        assert not event.errors and event["SUMMARY"] and event["DESCRIPTION"]
        assert event["DTSTART"].params["VALUE"] == "DATE"
        assert event.decoded("DTSTAMP").utcoffset() == timedelta(0)
        alert_days = [day - timedelta(days=days) for days in OFFSETS]
        expected_alerts = [datetime.combine(day, UTC_ALERT) for day in alert_days if day >= date.fromisoformat(as_of)]
        reminders = event.walk("VALARM")
        assert [alert.decoded("TRIGGER") for alert in reminders] == expected_alerts
        assert all(not alert.errors and alert["ACTION"] == "DISPLAY" and alert["DESCRIPTION"]
                   for alert in reminders)
        alarms += len(reminders)
    assert [event.decoded("DTSTART") for event in Calendar.from_ical(calendar.to_ical()).walk("VEVENT")] == expected
    return alarms


if __name__ == "__main__":
    assert run_cli("native", "help").splitlines() == run_cli("js", "help").splitlines()
    assert check_export(
        "2026-11-15", 30,
        "2026-11-17 2026-11-30 2026-11-30 2026-12-01 2026-12-01 "
        "2026-12-04 2026-12-06 2026-12-06 2026-12-07 2026-12-09",
    ) == 29
    assert check_export("2026-11-20", 14, "2026-11-30 2026-11-30 2026-12-01 2026-12-01") == 12
    assert check_export("2026-12-02", 14, "2026-12-04 2026-12-06 2026-12-06 2026-12-07 2026-12-09 2026-12-15") == 14
    assert check_export("2026-11-20", 1, "") == 0
    print("PASS icalendar recovery: 20 all-day events, 55 UTC reminders, empty window and Native/JS parity")
