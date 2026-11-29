from typing import Union
import uvicorn
from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from pymongo import timeout

from config import settings
from app.db.mongo import client
from app.routes import expenses_route, cash_route, reports_route
from app.services.cash_service import ensure_indexes as ensure_cash_indexes
from app.routes import authLiquor_route, creditsLiquor_route, dashboardLiquor_route, expensesLiquor_route, products_route, productsLiquor_route, sales_route, dashboard_route, auth_route, salesLiquor_route, seller_route, supplier_route
from app.services.creditsLiquor_service import ensure_credit_liquor_indexes
from app.services.product_history_service import ensure_indexes as ensure_product_history_indexes

app = FastAPI()

@app.on_event("startup")
def initialize_cash_indexes():
    ensure_cash_indexes()
    ensure_credit_liquor_indexes()
    ensure_product_history_indexes()


origins = settings.CORS_ORIGINS

app.add_middleware(
    CORSMiddleware,
    allow_origins=origins,
    allow_credentials="*" not in origins,
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.get("/api")
async def read_root():
    # db_url = os.getenv("PROJECT_NAME")
    db_url = settings.PROJECT_NAME
    print(db_url)
    
    return {"state": "api OK"}


@app.get('/api/health', include_in_schema=False)
def health():
    try:
        with timeout(5):
            client.admin.command('ping')
    except Exception:
        raise HTTPException(status_code=503, detail='Database unavailable') from None
    return {'status': 'ok', 'revision': settings.APP_REVISION}

app.include_router(auth_route.router, prefix='/api')
app.include_router(expenses_route.router, prefix='/api')
app.include_router(cash_route.router, prefix='/api')
app.include_router(reports_route.router, prefix='/api')
app.include_router(authLiquor_route.router, prefix='/api')
app.include_router(products_route.router, prefix='/api')
app.include_router(productsLiquor_route.router, prefix='/api')
app.include_router(seller_route.router, prefix='/api')
app.include_router(supplier_route.router, prefix='/api')
app.include_router(sales_route.router, prefix='/api')
app.include_router(salesLiquor_route.router, prefix='/api')
app.include_router(creditsLiquor_route.router, prefix='/api')
app.include_router(dashboard_route.router, prefix='/api')
app.include_router(dashboardLiquor_route.router, prefix='/api')
app.include_router(expensesLiquor_route.router, prefix='/api')

if __name__ == "__main__":
    uvicorn.run("main:app", host='0.0.0.0', port=8000, reload=True)
