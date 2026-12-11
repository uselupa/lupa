"""A "service" that never stops: it charges an order every half second.

Two things are wrong with it, and its own log shows neither: VIP orders get far too much discount,
and every sixth order fails with "unknown coupon" without saying which coupon.
"""
import os
import sys
import time

from shop.coupons import CouponService
from shop.orders import Order, OrderService


def main():
    orders, coupons = OrderService(), CouponService()
    print("demo started, pid", os.getpid(), flush=True)
    number = 0
    while True:
        number += 1
        order = Order(number, ("VIP-" if number % 4 == 0 else "C-") + str(100 + number % 7), 40.0, 1 + number % 5,
                      "customer" + str(number) + "@example.com", "4111 1111 1111 1111")
        try:
            amount = orders.process(order)
            if number % 3 == 0:
                amount = coupons.apply(order, amount, "WELC0ME5" if number % 6 == 0 else "welcome5")
            print("order", number, "charged ok", flush=True)
        except ValueError as failure:
            print("order", number, "failed:", failure, flush=True)
        time.sleep(float(sys.argv[1]) if len(sys.argv) > 1 else 0.5)


if __name__ == "__main__":
    main()
