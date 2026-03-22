#!/usr/bin/env python3
"""
Test script to create sample medical readings with proper patient linking
This allows testing the history screen with real data
"""
import requests
import json
from datetime import datetime, timedelta

# Config
BASE_URL = "http://localhost:8000"
TEST_EMAIL = "test_reading_user@team18.local"
TEST_PASSWORD = "Test@Reading#2026"

# Test data
READINGS_DATA = [
    # Patient 1 readings
    {"patient_name": "John Doe", "device_id": "ESP32-BLE-Monitor", "readings": [
        {"reading_type": "HR", "value": 72.0, "unit": "bpm", "raw_value": "72"},
        {"reading_type": "SPO2", "value": 98.0, "unit": "%", "raw_value": "98"},
        {"reading_type": "TEMP", "value": 36.8, "unit": "°C", "raw_value": "36.8"},
        {"reading_type": "HR", "value": 75.0, "unit": "bpm", "raw_value": "75"},
        {"reading_type": "SPO2", "value": 97.5, "unit": "%", "raw_value": "97.5"},
    ]},
    # Patient 2 readings
    {"patient_name": "Jane Smith", "device_id": "ESP32-WiFi-Monitor", "readings": [
        {"reading_type": "HR", "value": 68.0, "unit": "bpm", "raw_value": "68"},
        {"reading_type": "SPO2", "value": 99.0, "unit": "%", "raw_value": "99"},
        {"reading_type": "TEMP", "value": 37.0, "unit": "°C", "raw_value": "37.0"},
        {"reading_type": "HR", "value": 70.0, "unit": "bpm", "raw_value": "70"},
    ]},
]

def print_header(msg):
    print(f"\n{'='*70}")
    print(f"  {msg}")
    print(f"{'='*70}\n")

def auth():
    """Register/login user and get token"""
    print_header("STEP 1: AUTHENTICATION")
    
    # Try register first
    res = requests.post(f"{BASE_URL}/api/auth/register", json={
        "name": "Test Reading User",
        "phone": "+1234567890",
        "email": TEST_EMAIL,
        "password": TEST_PASSWORD,
    })
    
    if res.status_code == 201:
        print(f"✓ New user registered: {TEST_EMAIL}")
    elif res.status_code == 400:
        print(f"✓ User already exists, logging in...")
    else:
        print(f"✗ Register failed: {res.text}")
        return None
    
    # Login
    res = requests.post(f"{BASE_URL}/api/auth/login", json={
        "email": TEST_EMAIL,
        "password": TEST_PASSWORD,
    })
    
    if res.status_code == 200:
        data = res.json()
        token = data.get("access_token")
        print(f"✓ Token acquired: {token[:30]}...")
        return token
    else:
        print(f"✗ Login failed: {res.text}")
        return None

def get_patients(token):
    """Fetch all patients for current user"""
    print_header("STEP 2: FETCH PATIENTS")
    
    res = requests.get(f"{BASE_URL}/api/patients", 
        headers={"Authorization": f"Bearer {token}"})
    
    if res.status_code == 200:
        patients = res.json()
        print(f"✓ Found {len(patients)} patients")
        for p in patients:
            print(f"  - {p['name']} (ID: {p['id'][:8]}...)")
        return {p['name']: p for p in patients}
    else:
        print(f"✗ Failed to fetch patients: {res.text}")
        return {}

def create_patient(token, name):
    """Create a new patient"""
    print(f"  Creating patient: {name}")
    res = requests.post(f"{BASE_URL}/api/patients", 
        headers={"Authorization": f"Bearer {token}"},
        json={
            "name": name,
            "age": 25,
            "gender": "M",
            "blood_group": "O+",
            "medical_history": "Healthy",
        })
    
    if res.status_code == 201:
        patient = res.json()
        print(f"  ✓ Patient created: {patient['id'][:8]}...")
        return patient
    else:
        print(f"  ✗ Failed: {res.text}")
        return None

def register_device(token, device_id, connection_type="BLE"):
    """Register a device"""
    res = requests.post(f"{BASE_URL}/api/devices",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "device_id": device_id,
            "device_name": f"Device {device_id[:10]}",
            "connection_type": connection_type,
        })
    
    if res.status_code in [200, 201]:
        device = res.json()
        return device
    return None

def start_session(token, patient_id, device_id):
    """Start a monitoring session"""
    res = requests.post(f"{BASE_URL}/api/sessions",
        headers={"Authorization": f"Bearer {token}"},
        json={
            "patient_id": patient_id,
            "device_id": device_id,
            "session_name": f"Session {datetime.now().strftime('%Y-%m-%d %H:%M')}",
        })
    
    if res.status_code == 201:
        session = res.json()
        return session
    return None

def store_reading(token, patient_id, device_id, session_id, reading):
    """Store a single reading"""
    payload = {
        "patient_id": patient_id,
        "device_id": device_id,
        "session_id": session_id,
        "reading_type": reading["reading_type"],
        "value": reading["value"],
        "unit": reading["unit"],
        "raw_value": reading["raw_value"],
        "connection_mode": "BLE",
    }
    
    res = requests.post(f"{BASE_URL}/api/readings",
        headers={"Authorization": f"Bearer {token}"},
        json=payload)
    
    if res.status_code == 201:
        return res.json()
    return None

def end_session(token, session_id):
    """End a monitoring session"""
    res = requests.post(f"{BASE_URL}/api/sessions/{session_id}/end",
        headers={"Authorization": f"Bearer {token}"},
        json={"notes": "Test session completed"})
    
    return res.status_code == 200

def main():
    token = auth()
    if not token:
        return
    
    # Get or create patients
    print_header("STEP 2: CREATE/GET PATIENTS")
    patients_map = get_patients(token)
    patients = []
    
    for data in READINGS_DATA:
        patient_name = data["patient_name"]
        if patient_name in patients_map:
            patients.append(patients_map[patient_name])
            print(f"✓ Using existing patient: {patient_name}")
        else:
            patient = create_patient(token, patient_name)
            if patient:
                patients.append(patient)
            else:
                return
    
    # Register devices
    print_header("STEP 3: REGISTER DEVICES")
    devices = {}
    for data in READINGS_DATA:
        device_id = data["device_id"]
        if device_id not in devices:
            device = register_device(token, device_id, "BLE")
            if device:
                devices[device_id] = device
                print(f"✓ Device registered: {device_id}")
            else:
                print(f"✗ Failed to register device: {device_id}")
                return
    
    # Create sessions and store readings
    print_header("STEP 4: CREATE SESSIONS AND STORE READINGS")
    
    for i, (patient, data) in enumerate(zip(patients, READINGS_DATA)):
        device_id = data["device_id"]
        print(f"\nPatient: {patient['name']} ({patient['id'][:8]}...)")
        
        # Start session
        session = start_session(token, patient['id'], device_id)
        if not session:
            print(f"  ✗ Failed to start session")
            continue
        
        print(f"  ✓ Session started: {session['id'][:8]}...")
        
        # Store readings
        for j, reading in enumerate(data["readings"]):
            stored = store_reading(token, patient['id'], device_id, session['id'], reading)
            if stored:
                print(f"    ✓ Reading {j+1}: {reading['reading_type']}={reading['value']} {reading['unit']}")
            else:
                print(f"    ✗ Failed to store reading {j+1}")
    
    # Summary
    print_header("✓ TEST DATA CREATION COMPLETE")
    print(f"""
To view the historical data:
1. Open the Medical App
2. Tap "View Reading History"
3. Select a patient
4. You should see the readings in both List and Chart tabs
    """)

if __name__ == "__main__":
    main()
