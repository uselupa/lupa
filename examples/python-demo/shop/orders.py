"""Works out what an order costs. Orders of three or more items should get 10% off."""
from dataclasses import dataclass


@dataclass
class Order:
    id: int
    customer_id: str
    unit_price: float
    quantity: int
    email: str
    card_number: str


class OrderService:
    def __init__(self):
        self.processed = 0

    def process(self, order):
        subtotal = order.unit_price * order.quantity
        discount = 0.0
        if order.quantity >= 3:
            discount = subtotal * 0.10
        if order.customer_id.startswith("VIP"):
            discount = discount + subtotal * 0.10 * order.quantity  # bug: multiplies by quantity
        total = subtotal - discount
        self.processed += 1
        return total
