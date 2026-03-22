#!/usr/bin/env python3
"""
Diagnostic script to check sessions and readings in database
"""
import requests
import json
from datetime import datetime

BASE_URL = "http://127.0.0.1:8000"
TEST_EMAIL = "test_reading_user@team18.local"
TEST_PASSWORD = "Test@Reading#2026"

print("=" * 70)
print(" DIAGNOSTIC: Checking Sessions & Readings Data")
print("=" * 70)

# Step 1: Login
print("\n[1] Logging in...")
res = requests.post(f"{BASE_URL}/api/auth/login", json={
    "email": TEST_EMAIL,
    "password": TEST_PASSWORD,
})

if res.status_code != 200:
    print(f"✗ Login failed: {res.text}")
    exit(1)

data = res.json()
token = data["access_token"]
print(f"✓ Token: {token[:30]}...")

headers = {"Authorization": f"Bearer {token}"}

# Step 2: Get patients
print("\n[2] Fetching patients...")
res = requests.get(f"{BASE_URL}/api/patients", headers=headers)
if res.status_code == 200:
    patients = res.json()
    print(f"✓ Found {len(patients)} patients:")
    for p in patients:
        print(f"  - {p.get('name')} (ID: {p.get('id')})")
else:
    print(f"✗ Failed: {res.text}")

# Step 3: Get all sessions
print("\n[3] Fetching ALL sessions (no patient filter)...")
res = requests.get(f"{BASE_URL}/api/sessions", headers=headers)
if res.status_code == 200:
    sessions = res.json()
    print(f"✓ Found {len(sessions)} total sessions")
    for s in sessions[:3]:  # Show first 3
        print(f"  - Patient: {s.get('patient_id')}, Start: {s.get('start_time')}, Readings: {s.get('reading_count', 0)}")
    if len(sessions) > 3:
        print(f"  ... and {len(sessions) - 3} more")
else:
    print(f"✗ Failed: {res.text}")

# Step 4: Get sessions for each patient
if patients:
    print(f"\n[4] Fetching sessions PER PATIENT...")
    for patient in patients[:2]:
        pid = patient.get('id')
        pname = patient.get('name')
        res = requests.get(f"{BASE_URL}/api/sessions", 
            params={"patient_id": pid},
            headers=headers)
        if res.status_code == 200:
            psessions = res.json()
            print(f"✓ {pname}: {len(psessions)} sessions")
            for s in psessions[:1]:
                print(f"    Start: {s.get('start_time')}")
        else:
            print(f"✗ {pname}: {res.text}")

# Step 5: Get readings data
print("\n[5] Fetching ALL readings (no filters)...")
res = requests.get(f"{BASE_URL}/api/readings", 
    params={"limit": 20},
    headers=headers)
if res.status_code == 200:
    readings = res.json()
    print(f"✓ Found {len(readings)} readings (showing first 5):")
    for r in readings[:5]:
        ts = r.get('timestamp', '')
        ptype = r.get('reading_type')
        val = r.get('value')
        print(f"  - {ts[:10]} {ptype}: {val} (Patient: {r.get('patient_id')[:8]}...)")
else:
    print(f"✗ Failed: {res.text}")

# Step 6: Test date range filtering
print("\n[6] Testing DATE RANGE filtering (March 21-22, 2026)...")
res = requests.get(f"{BASE_URL}/api/readings", 
    params={
        "limit": 50,
        "start_date": "2026-03-21T00:00:00",
        "end_date": "2026-03-23T00:00:00",
    },
    headers=headers)
if res.status_code == 200:
    readings = res.json()
    print(f"✓ Found {len(readings)} readings in date range")
    if readings:
        for r in readings[:3]:
            print(f"  - {r.get('timestamp')} ({r.get('reading_type'), r.get('value')})")
else:
    print(f"✗ Failed: {res.text}")

print("\n" + "=" * 70)
print(" END DIAGNOSTIC")
print("=" * 70)
