"""A small FastAPI service with the two faults of the other demos: VIP orders get far too much
discount, and an unknown coupon fails without saying which one.

    uvicorn main:app --port 8000
    curl -X POST localhost:8000/orders -H 'content-type: application/json' \
         -d '{"customer_id": "VIP-7", "unit_price": 40, "quantity": 5, "email": "a@example.com"}'
"""
from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel

app = FastAPI()
COUPONS = {"WELCOME5": 5.0, "SPRING10": 10.0}
ORDERS = {}


class OrderIn(BaseModel):
    customer_id: str
    unit_price: float
    quantity: int
    email: str
    coupon: str | None = None


def price(order):
    subtotal = order.unit_price * order.quantity
    discount = 0.0
    if order.quantity >= 3:
        discount = subtotal * 0.10
    if order.customer_id.startswith("VIP"):
        discount = discount + subtotal * 0.10 * order.quantity  # bug: multiplies by quantity
    return subtotal - discount


def coupon_value(code):
    value = COUPONS.get(code.strip().upper())
    if value is None:
        raise KeyError("unknown coupon")  # the message does not say which one
    return value


@app.post("/orders")
async def create_order(order: OrderIn, authorization: str | None = Header(default=None)):
    total = price(order)
    if order.coupon:
        try:
            total = max(0.0, total - coupon_value(order.coupon))
        except KeyError:
            raise HTTPException(status_code=422, detail="unknown coupon")
    number = len(ORDERS) + 1
    ORDERS[number] = total
    return {"id": number, "total": total}


@app.get("/orders/{number}")
def read_order(number: int):
    total = ORDERS.get(number)
    if total is None:
        raise HTTPException(status_code=404, detail="no such order")
    return {"id": number, "total": total}
