import urllib.parse
from motor.motor_asyncio import AsyncIOMotorClient

# MongoDB Atlas credentials
_MONGO_USER = "anagha231269"
_MONGO_PASS = urllib.parse.quote_plus("Anagha12345")
MONGO_URI = (
    f"mongodb+srv://{_MONGO_USER}:{_MONGO_PASS}"
    "@cluster0.mwz7d.mongodb.net/Dass_project"
    "?appName=Cluster0"
)
DB_NAME = "Dass_project"

_client: AsyncIOMotorClient = None
_db = None


def get_database():
    return _db


async def connect_to_mongo():
    global _client, _db
    _client = AsyncIOMotorClient(MONGO_URI, serverSelectionTimeoutMS=10000)
    # Ping to confirm connection
    await _client.admin.command("ping")
    _db = _client[DB_NAME]
    print(f"✅  Connected to MongoDB Atlas — database: {DB_NAME}")


async def close_mongo_connection():
    global _client
    if _client:
        _client.close()
        print("🔌  MongoDB connection closed")
