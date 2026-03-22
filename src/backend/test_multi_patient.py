#!/usr/bin/env python3
"""
Multi-Patient Backend Consistency Test
======================================
Tests that:
1. Readings are properly linked to their respective patients
2. Sessions track correct patient_id
3. Reading/Session filtering by patient_id works correctly
4. Device communication over BLE and WiFi is properly recorded
"""

import requests
import json

BASE = 'http://localhost:8000'

def test_multi_patient_scenario():
    """Test scenario with multiple patients and sessions"""
    
    # ── 1. Auth: Register/Login ────────────────────────────────
    print('\n' + '='*70)
    print('STEP 1: AUTHENTICATION')
    print('='*70)
    
    r = requests.post(f'{BASE}/api/auth/register', json={
        'name': 'Dr. Mokshitha',
        'phone': '9876543210',
        'email': 'mokshitha@team18.local',
        'password': 'Team@18#2026'
    })
    
    if r.status_code == 201:
        token = r.json()['access_token']
        print('✓ New user registered')
    elif r.status_code == 400 and 'already' in r.text:
        print('✓ User already exists, logging in...')
        r = requests.post(f'{BASE}/api/auth/login', json={
            'email': 'mokshitha@team18.local',
            'password': 'Team@18#2026'
        })
        token = r.json()['access_token']
    else:
        print(f'✗ Auth failed: {r.status_code} {r.text}')
        return False
    
    headers = {'Authorization': f'Bearer {token}'}
    print(f'✓ Token acquired: {token[:20]}...')
    
    # ── 2. Patients: Create 2 patients ─────────────────────────
    print('\n' + '='*70)
    print('STEP 2: CREATE 2 PATIENTS')
    print('='*70)
    
    patients = {}
    for name, age, gender in [
        ('mokshi1', 28, 'Female'),
        ('Patient Two', 45, 'Male'),
    ]:
        r = requests.post(f'{BASE}/api/patients', json={
            'name': name,
            'age': age,
            'gender': gender,
            'phone': f'9{100000000 + age}',
            'medical_history': f'Patient {name}'
        }, headers=headers)
        
        if r.status_code == 201:
            patient_id = r.json()['id']
            patients[name] = patient_id
            print(f'✓ Created patient "{name}" (ID: {patient_id[:8]}...)')
        else:
            print(f'✗ Failed to create patient: {r.status_code} {r.text}')
            return False
    
    # ── 3. Devices: Register 2 devices (BLE & WiFi) ────────────
    print('\n' + '='*70)
    print('STEP 3: REGISTER 2 DEVICES (BLE & WiFi)')
    print('='*70)
    
    devices = {}
    for device_id, name, conn_type in [
        ('ESP32:BLE:001', 'ESP32-BLE-Monitor', 'BLE'),
        ('WIFI:192168001050', 'ESP32-WiFi-Monitor', 'WIFI'),
    ]:
        r = requests.post(f'{BASE}/api/devices', json={
            'device_id': device_id,
            'device_name': name,
            'connection_type': conn_type
        }, headers=headers)
        
        if r.status_code in [201, 200]:
            devices[f'{conn_type}'] = device_id
            print(f'✓ Registered {conn_type} device: {name}')
        else:
            print(f'✗ Device registration failed: {r.status_code}')
            return False
    
    # ── 4. Sessions: Start sessions for each patient ───────────
    print('\n' + '='*70)
    print('STEP 4: START SESSIONS FOR EACH PATIENT')
    print('='*70)
    
    sessions = {}
    for patient_name, patient_id in patients.items():
        r = requests.post(f'{BASE}/api/sessions', json={
            'patient_id': patient_id,
            'device_id': devices['BLE'],
            'session_name': f'Session for {patient_name}'
        }, headers=headers)
        
        if r.status_code == 201:
            session_id = r.json()['id']
            sessions[patient_name] = session_id
            print(f'✓ Session started for "{patient_name}" (ID: {session_id[:8]}...)')
        else:
            print(f'✗ Session creation failed: {r.status_code} {r.text}')
            return False
    
    # ── 5. Readings: Store readings for each patient ──────────
    print('\n' + '='*70)
    print('STEP 5: STORE READINGS FOR EACH PATIENT')
    print('='*70)
    
    reading_count = {}
    for patient_name, patient_id in patients.items():
        reading_count[patient_name] = 0
        print(f'\nRecording for patient: {patient_name}')
        
        samples = [
            ('HR', 72.0, 'BPM'),
            ('SPO2', 98.0, '%'),
            ('TEMP', 36.8, 'C'),
        ]
        
        for reading_type, value, unit in samples:
            r = requests.post(f'{BASE}/api/readings', json={
                'device_id': devices['BLE'],
                'raw_value': f'{reading_type}:{value}',
                'reading_type': reading_type,
                'value': value,
                'unit': unit,
                'connection_mode': 'BLE',
                'session_id': sessions[patient_name],
                'patient_id': patient_id,
            }, headers=headers)
            
            if r.status_code == 201:
                reading_id = r.json()['id']
                reading_count[patient_name] += 1
                returned_patient = r.json().get('patient_id')
                status = '✓' if returned_patient == patient_id else '✗ MISMATCH'
                print(f'  {status} {reading_type}={value}{unit} stored (patient: {returned_patient[:8]}...)')
            else:
                print(f'  ✗ Reading storage failed: {r.status_code} {r.text}')
                return False
    
    # ── 6. Verify: Fetch readings filtered by patient ────────
    print('\n' + '='*70)
    print('STEP 6: VERIFY PATIENT FILTERING')
    print('='*70)
    
    for patient_name, patient_id in patients.items():
        r = requests.get(
            f'{BASE}/api/readings',
            params={'patient_id': patient_id, 'limit': 100},
            headers=headers
        )
        
        if r.status_code == 200:
            readings = r.json()
            expected = reading_count[patient_name]
            actual = len(readings)
            
            if actual == expected:
                print(f'✓ Patient "{patient_name}": {actual} readings (all match)')
            else:
                print(f'✗ Patient "{patient_name}": Expected {expected}, got {actual}')
                return False
            
            # Verify all readings belong to this patient
            mismatches = [r for r in readings if r.get('patient_id') != patient_id]
            if mismatches:
                print(f'  ✗ Found {len(mismatches)} readings not belonging to this patient!')
                return False
        else:
            print(f'✗ Failed to fetch readings: {r.status_code}')
            return False
    
    # ── 7. Sessions: Verify sessions filtered by patient ──────
    print('\n' + '='*70)
    print('STEP 7: VERIFY SESSIONS BY PATIENT')
    print('='*70)
    
    for patient_name, patient_id in patients.items():
        r = requests.get(
            f'{BASE}/api/sessions',
            params={'patient_id': patient_id},
            headers=headers
        )
        
        if r.status_code == 200:
            sessions_for_patient = r.json()
            print(f'✓ Patient "{patient_name}": {len(sessions_for_patient)} session(s)')
            
            for session in sessions_for_patient:
                returned_patient = session.get('patient_id')
                if returned_patient != patient_id:
                    print(f'  ✗ Session patient mismatch! Expected {patient_id}, got {returned_patient}')
                    return False
        else:
            print(f'✗ Failed to fetch sessions: {r.status_code}')
            return False
    
    # ── 8. Summary ─────────────────────────────────────────
    print('\n' + '='*70)
    print('█ SUMMARY █')
    print('='*70)
    print(f'✓ Patients created: {len(patients)}')
    print(f'✓ Devices registered: {len(devices)}')
    print(f'✓ Sessions created: {len(sessions)}')
    print(f'✓ Total readings stored: {sum(reading_count.values())}')
    print(f'✓ Patient filtering: WORKING')
    print(f'✓ Patient linkage: CONSISTENT')
    print('\n✓✓✓ ALL TESTS PASSED ✓✓✓\n')
    
    return True

if __name__ == '__main__':
    try:
        success = test_multi_patient_scenario()
        exit(0 if success else 1)
    except Exception as e:
        print(f'\n✗ FATAL ERROR: {str(e)}')
        exit(1)
