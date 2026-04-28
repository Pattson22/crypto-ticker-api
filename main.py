from fastapi import FastAPI
import random
from datetime import datetime

app = FastAPI(title="Crypto Ticker API", version="1.0")

@app.get("/")
def health_check():
    return {"status": "healthy", "server_time": datetime.utcnow().isoformat()}

@app.get("/api/v1/ticker")
def get_prices():
    # Simulating live fluctuating data
    return {
        "BTC": round(random.uniform(60000.0, 65000.0), 2),
        "ETH": round(random.uniform(3000.0, 3500.0), 2),
        "SOL": round(random.uniform(100.0, 150.0), 2),
        "timestamp": datetime.utcnow().isoformat()
    }
