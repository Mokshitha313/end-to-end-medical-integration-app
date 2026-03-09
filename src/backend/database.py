import asyncio
import urllib.parse
from motor.motor_asyncio import AsyncIOMotorClient

# MongoDB Atlas credentials
_MONGO_USER = "anagha231269"
_MONGO_PASS = urllib.parse.quote_plus("Anagha12345")

MONGO_URI = (
    f"mongodb+srv://{_MONGO_USER}:{_MONGO_PASS}"
    "@cluster0.mwz7d.mongodb.net/Dass_project"
    "?retryWrites=true&w=majority&appName=Cluster0"
)

DB_NAME = "Dass_project"

_client: AsyncIOMotorClient = None
_db = None
_heartbeat_task = None


def get_database():
    return _db


async def _keep_alive():
    """Ping MongoDB every 30 minutes to prevent Atlas free tier from pausing."""
    while True:
        await asyncio.sleep(1800)  # 30 minutes
        try:
            await _client.admin.command("ping")
            print("MongoDB keep-alive ping sent")
        except Exception as e:
            print(f"⚠️  MongoDB keep-alive ping failed: {e}")


async def connect_to_mongo():
    global _client, _db, _heartbeat_task
    _client = AsyncIOMotorClient(
        MONGO_URI,
        serverSelectionTimeoutMS=30000,  # increased to 30s for slow networks
        connectTimeoutMS=30000,
        socketTimeoutMS=30000,
    )
    # Ping to confirm connection
    await _client.admin.command("ping")
    _db = _client[DB_NAME]
    print(f"✅  Connected to MongoDB Atlas — database: {DB_NAME}")

    # Start heartbeat to prevent Atlas free tier auto-pause
    _heartbeat_task = asyncio.create_task(_keep_alive())


async def close_mongo_connection():
    global _client, _heartbeat_task
    if _heartbeat_task:
        _heartbeat_task.cancel()
    if _client:
        _client.close()
    print("MongoDB connection closed")