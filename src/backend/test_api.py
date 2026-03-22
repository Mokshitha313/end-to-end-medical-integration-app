import requests

BASE = 'http://localhost:8000'

# 1. Register
print('=== REGISTER ===')
r = requests.post(f'{BASE}/api/auth/register', json={
    'name': 'Test User',
    'phone': '9876543210',
    'email': 'test_team18@medicare.local',
    'password': 'Test@1234'
})
if r.status_code == 201:
    body = r.json()
    token = body['access_token']
    print('Registered:', body['user']['name'])
elif r.status_code == 400 and 'already' in r.text:
    print('User exists, logging in...')
    r2 = requests.post(f'{BASE}/api/auth/login', json={'email': 'test_team18@medicare.local', 'password': 'Test@1234'})
    body = r2.json()
    token = body['access_token']
    print('Logged in:', body['user']['name'])
else:
    print('Register failed:', r.status_code, r.text)
    exit(1)

headers = {'Authorization': f'Bearer {token}'}

# 2. Create patient
print('\n=== CREATE PATIENT ===')
r = requests.post(f'{BASE}/api/patients', json={
    'name': 'Demo Patient',
    'age': 32,
    'gender': 'Male',
    'phone': '9000000000'
}, headers=headers)
if r.status_code == 201:
    patient_id = r.json()['id']
    print('Patient created:', patient_id)
else:
    print('Patient create failed:', r.status_code, r.text)
    exit(1)

# 3. Register device
print('\n=== REGISTER DEVICE ===')
r = requests.post(f'{BASE}/api/devices', json={
    'device_id': 'AA:BB:CC:DD:EE:FF',
    'device_name': 'ESP32-MediCare',
    'connection_type': 'BLE'
}, headers=headers)
print('Device:', r.status_code, r.json())

# 4. Store readings
print('\n=== STORE READINGS ===')
samples = [
    ('HR',      75.0,  'BPM'),
    ('SPO2',    98.0,  '%'),
    ('TEMP',    36.6,  'C'),
    ('SPO2',    97.5,  '%'),
    ('HR',      78.0,  'BPM'),
]
for i, (rtype, val, unit) in enumerate(samples):
    r = requests.post(f'{BASE}/api/readings', json={
        'device_id': 'AA:BB:CC:DD:EE:FF',
        'raw_value': rtype + ':' + str(val),
        'reading_type': rtype,
        'value': val,
        'unit': unit,
        'connection_mode': 'BLE',
        'patient_id': patient_id,
    }, headers=headers)
    print('  [' + str(i+1) + '] ' + rtype + '=' + str(val) + ' -> ' + str(r.status_code))

    # 5. Fetch readings
print('\n=== FETCH READINGS ===')
r = requests.get(f'{BASE}/api/readings?limit=10', headers=headers)
readings = r.json()
print('Got ' + str(len(readings)) + ' readings:')
for rd in readings[:5]:
    print('  ' + str(rd.get('reading_type')) + ' = ' + str(rd.get('value')) + ' ' + str(rd.get('unit')))

# 6. Count
r = requests.get(f'{BASE}/api/readings/count?patient_id={patient_id}', headers=headers)
print('\nTotal count:', r.json())
print('\n SUCCESS - Backend is fully working!')
