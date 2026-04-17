from fastapi import APIRouter, Depends, HTTPException, Query, WebSocket, WebSocketDisconnect
from datetime import datetime, timezone
from typing import Optional, List
from bson import ObjectId
from bson.errors import InvalidId
import base64
import os
import uuid
import wave
import re

from database import get_database
from models.reading import ReadingCreate, ReadingResponse
from routers.auth import get_current_user

router = APIRouter(prefix="/api/readings", tags=["readings"])

active_reading_connections: List[WebSocket] = []


def _looks_like_audio_filename(raw_value: str) -> bool:
    base_name = os.path.basename(raw_value.strip())
    if not base_name:
        return False

    lower = base_name.lower()
    if lower.endswith('.wav'):
        return True

    # Legacy case: filename stored without extension, commonly UUID-like.
    if re.fullmatch(r"[a-fA-F0-9-]{16,}", base_name):
        return True

    return False


def _infer_audio_file_path(doc: dict) -> Optional[str]:
    """Infer audio_file_path for legacy AUDIO readings that don't have it."""
    if doc.get("audio_file_path"):
        return doc.get("audio_file_path")

    if (doc.get("reading_type") or "").upper() != "AUDIO":
        return None

    raw_value = (doc.get("raw_value") or "").strip()
    if not raw_value:
        return None
    if not _looks_like_audio_filename(raw_value):
        return None

    uploads_dir = os.path.join(os.getcwd(), "uploads", "audio")
    base_name = os.path.basename(raw_value)

    candidates: List[str] = []
    if base_name.lower().endswith(".wav"):
        candidates.append(base_name)
    else:
        candidates.append(f"{base_name}.wav")
        candidates.append(base_name)

    for filename in candidates:
        file_path = os.path.join(uploads_dir, filename)
        if os.path.isfile(file_path):
            return f"/uploads/audio/{filename}"

    return None


def _parse_iso_datetime(value: str) -> datetime:
    raw = value.strip()
    # Flutter emits UTC timestamps ending with 'Z'; Python 3.10 fromisoformat
    # accepts '+00:00' but not a literal 'Z'.
    if raw.endswith("Z"):
        raw = f"{raw[:-1]}+00:00"
    dt = datetime.fromisoformat(raw)
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


@router.post("", response_model=ReadingResponse, status_code=201)
async def store_reading(
    data: ReadingCreate,
    current_user: dict = Depends(get_current_user),
):
    db = get_database()
    user_id = str(current_user["_id"])
    now = datetime.now(timezone.utc)

    # Device must be registered first
    device_doc = await db.devices.find_one({"user_id": user_id, "device_id": data.device_id})
    if not device_doc:
        raise HTTPException(status_code=404, detail="Device not registered")

    connection_mode = data.connection_mode.upper()
    if connection_mode not in {"BLE", "WIFI", "MIC"}:
        raise HTTPException(status_code=400, detail="connection_mode must be BLE, WIFI, or MIC")

    if connection_mode in {"BLE", "WIFI"} and device_doc.get("connection_type", "BLE").upper() != connection_mode:
        raise HTTPException(status_code=400, detail="connection_mode must match the registered device connection type")

    session_doc = None
    session_oid = None
    resolved_patient_id = data.patient_id

    if data.session_id:
        try:
            session_oid = ObjectId(data.session_id)
        except InvalidId:
            raise HTTPException(status_code=400, detail="Invalid session_id")

        session_doc = await db.sessions.find_one({"_id": session_oid, "user_id": user_id})
        if not session_doc:
            raise HTTPException(status_code=404, detail="Session not found")

        session_patient_id = session_doc.get("patient_id")
        if not resolved_patient_id and session_patient_id:
            resolved_patient_id = session_patient_id
        elif session_patient_id and resolved_patient_id and resolved_patient_id != session_patient_id:
            raise HTTPException(
                status_code=400,
                detail="patient_id does not match the selected session",
            )

        if session_doc.get("device_id") != data.device_id:
            raise HTTPException(
                status_code=400,
                detail="device_id does not match the selected session",
            )

        # ensure session is pinned to patient if not set
        if not session_patient_id and resolved_patient_id:
            await db.sessions.update_one(
                {"_id": session_oid},
                {"$set": {"patient_id": resolved_patient_id}},
            )

    # Unassigned readings are allowed. Validate patient only when provided.
    if resolved_patient_id:
        try:
            patient_oid = ObjectId(resolved_patient_id)
        except InvalidId:
            raise HTTPException(status_code=400, detail="Invalid patient_id")

        patient_doc = await db.patients.find_one({"_id": patient_oid, "user_id": user_id})
        if not patient_doc:
            raise HTTPException(status_code=404, detail="Patient not found")

    # Keep the same reading_type naming for analytics
    reading_type = data.reading_type.upper() if data.reading_type else None
    if not reading_type and data.audio_data:
        reading_type = "AUDIO"

    # Handle audio data: save as WAV file
    audio_file_path = None
    if data.audio_data:
        # Create uploads directory if it doesn't exist
        uploads_dir = os.path.join(os.getcwd(), "uploads", "audio")
        os.makedirs(uploads_dir, exist_ok=True)
        
        # Decode base64 audio data
        try:
            audio_bytes = base64.b64decode(data.audio_data)
        except Exception as e:
            raise HTTPException(status_code=400, detail=f"Invalid base64 audio data: {str(e)}")
        
        # Generate unique filename
        file_id = str(uuid.uuid4())
        filename = f"{file_id}.wav"
        file_path = os.path.join(uploads_dir, filename)
        
        # Audio bytes are already a complete WAV file — save directly
        with open(file_path, 'wb') as f:
         f.write(audio_bytes)
        audio_file_path = f"/uploads/audio/{filename}"

    doc = {
        "user_id": user_id,
        "device_id": data.device_id,
        "raw_value": data.raw_value,
        "reading_type": reading_type,
        "value": data.value,
        "unit": data.unit,
        "timestamp": now,
        "connection_mode": data.connection_mode.upper(),
        "session_id": data.session_id,
        "patient_id": resolved_patient_id,
        "audio_file_path": audio_file_path,
        "signal_points": data.signal_points,
    }

    result = await db.readings.insert_one(doc)

    # Increment session reading count if session_id provided
    if session_oid is not None:
        await db.sessions.update_one(
            {"_id": session_oid},
            {"$inc": {"reading_count": 1}},
        )

    reading_response = ReadingResponse(
        id=str(result.inserted_id),
        user_id=user_id,
        device_id=data.device_id,
        raw_value=data.raw_value,
        reading_type=reading_type,
        value=data.value,
        unit=data.unit,
        timestamp=now,
        connection_mode=data.connection_mode.upper(),
        session_id=data.session_id,
        patient_id=resolved_patient_id,
        audio_file_path=audio_file_path,
        signal_points=data.signal_points,
    )

    # stream update to live WS subscribers
    for conn in list(active_reading_connections):
        try:
            await conn.send_json({"event": "new_reading", "reading": reading_response.dict()})
        except Exception:
            active_reading_connections.remove(conn)

    return reading_response


@router.get("", response_model=list[ReadingResponse])
async def get_readings(
    current_user: dict = Depends(get_current_user),
    device_id: Optional[str] = Query(None),
    patient_id: Optional[str] = Query(None),
    session_id: Optional[str] = Query(None),
    reading_type: Optional[str] = Query(None),
    connection_mode: Optional[str] = Query(None),
    audio_only: bool = Query(False),
    start_date: Optional[str] = Query(None),   # ISO format: 2025-01-01T00:00:00
    end_date: Optional[str] = Query(None),
    limit: int = Query(50, ge=1, le=500),
    skip: int = Query(0, ge=0),
):
    db = get_database()
    user_id = str(current_user["_id"])
    query: dict = {"user_id": user_id}
    if device_id:
        query["device_id"] = device_id
    if patient_id:
        query["patient_id"] = patient_id
    if session_id:
        query["session_id"] = session_id
    if reading_type:
        query["reading_type"] = reading_type.upper()
    if connection_mode:
        normalized_mode = connection_mode.upper()
        if normalized_mode not in {"BLE", "WIFI", "MIC"}:
            raise HTTPException(status_code=400, detail="connection_mode must be BLE, WIFI, or MIC")
        query["connection_mode"] = normalized_mode
    if audio_only:
        query["audio_file_path"] = {"$nin": [None, ""]}
    if start_date or end_date:
        ts_filter = {}
        if start_date:
            ts_filter["$gte"] = _parse_iso_datetime(start_date)
        if end_date:
            ts_filter["$lte"] = _parse_iso_datetime(end_date)
        query["timestamp"] = ts_filter

    cursor = db.readings.find(query).sort("timestamp", -1).skip(skip).limit(limit)
    result = []
    async for doc in cursor:
        inferred_audio_path = _infer_audio_file_path(doc)
        if inferred_audio_path and not doc.get("audio_file_path"):
            doc["audio_file_path"] = inferred_audio_path
            await db.readings.update_one(
                {"_id": doc["_id"]},
                {"$set": {"audio_file_path": inferred_audio_path}},
            )
        result.append(_doc_to_response(doc))
    return result


@router.get("/count")
async def count_readings(
    current_user: dict = Depends(get_current_user),
    patient_id: Optional[str] = Query(None),
):
    db = get_database()
    user_id = str(current_user["_id"])
    query: dict = {"user_id": user_id}
    if patient_id:
        query["patient_id"] = patient_id
    total = await db.readings.count_documents(query)
    return {"count": total}


@router.websocket("/ws")
async def stream_readings_ws(websocket: WebSocket):
    await websocket.accept()
    active_reading_connections.append(websocket)
    try:
        while True:
            payload = await websocket.receive_json()
            try:
                reading_payload = ReadingCreate(**payload)
            except Exception as e:
                await websocket.send_json({"event": "error", "detail": str(e)})
                continue

            # send live stream message to connected clients
            broadcast_payload = {
                "event": "live_reading",
                "reading": {
                    "device_id": reading_payload.device_id,
                    "raw_value": reading_payload.raw_value,
                    "reading_type": reading_payload.reading_type,
                    "value": reading_payload.value,
                    "unit": reading_payload.unit,
                    "connection_mode": reading_payload.connection_mode,
                    "session_id": reading_payload.session_id,
                    "patient_id": reading_payload.patient_id,
                    "audio_data": reading_payload.audio_data,
                    "signal_points": reading_payload.signal_points,
                    "timestamp": datetime.now(timezone.utc).isoformat(),
                },
            }

            for conn in list(active_reading_connections):
                try:
                    await conn.send_json(broadcast_payload)
                except Exception:
                    active_reading_connections.remove(conn)

            await websocket.send_json({"event": "accepted", "reading": reading_payload.dict()})
    except WebSocketDisconnect:
        pass
    finally:
        if websocket in active_reading_connections:
            active_reading_connections.remove(websocket)


@router.get("/summary")
async def get_summary(
    current_user: dict = Depends(get_current_user),
    patient_id: Optional[str] = Query(None),
):
    """Get min/max/avg for each reading type — for a patient or all readings."""
    db = get_database()
    user_id = str(current_user["_id"])
    match: dict = {"user_id": user_id, "value": {"$ne": None}}
    if patient_id:
        match["patient_id"] = patient_id

    pipeline = [
        {"$match": match},
        {"$group": {
            "_id": "$reading_type",
            "min": {"$min": "$value"},
            "max": {"$max": "$value"},
            "avg": {"$avg": "$value"},
            "count": {"$sum": 1},
            "unit": {"$first": "$unit"},
        }},
    ]
    cursor = db.readings.aggregate(pipeline)
    result = {}
    async for doc in cursor:
        if doc["_id"]:
            result[doc["_id"]] = {
                "min": round(doc["min"], 2),
                "max": round(doc["max"], 2),
                "avg": round(doc["avg"], 2),
                "count": doc["count"],
                "unit": doc["unit"],
            }
    return result


def _doc_to_response(doc: dict) -> ReadingResponse:
    return ReadingResponse(
        id=str(doc["_id"]),
        user_id=doc["user_id"],
        device_id=doc["device_id"],
        raw_value=doc["raw_value"],
        reading_type=doc.get("reading_type"),
        value=doc.get("value"),
        unit=doc.get("unit"),
        timestamp=doc["timestamp"],
        connection_mode=doc["connection_mode"],
        session_id=doc.get("session_id"),
        patient_id=doc.get("patient_id"),
        audio_file_path=doc.get("audio_file_path"),
        signal_points=doc.get("signal_points"),
    )