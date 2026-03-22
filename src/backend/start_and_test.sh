#!/bin/bash

# Start backend in the background
source venv/bin/activate
echo "Starting backend..."
python3 main.py &
BACKEND_PID=$!
echo "Backend PID: $BACKEND_PID"

# Wait for backend to fully start (check for port readiness)
echo "Waiting for backend to be ready..."
for i in {1..30}; do
    if curl -s http://127.0.0.1:8000/ > /dev/null 2>&1; then
        echo "✓ Backend is ready!"
        break
    fi
    if [ $i -eq 30 ]; then
        echo "✗ Backend failed to start"
        kill $BACKEND_PID 2>/dev/null || true
        exit 1
    fi
    sleep 1
done

# Run the test script
echo ""
echo "Starting test script..."
python3 test_readings_data.py

# Keep backend running for a bit more (tests might need time)
sleep 5

# Clean up
kill $BACKEND_PID 2>/dev/null || true
echo ""
echo "Done!"
