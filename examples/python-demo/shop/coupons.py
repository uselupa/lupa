"""Takes a coupon's value off an amount. Unknown codes are rejected."""


class CouponService:
    def __init__(self):
        self.coupons = {"WELCOME5": 5.0, "SPRING10": 10.0}

    def apply(self, order, amount, code):
        normalized = code.strip().upper()
        value = self.lookup(normalized)
        result = amount - value
        return 0 if result < 0 else result

    def lookup(self, code):
        value = self.coupons.get(code)
        if value is None:
            raise ValueError("unknown coupon")  # the message does not say which one
        return value
