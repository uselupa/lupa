from django.db import connection
from django.http import JsonResponse
from django.views import View
from django.views.decorators.csrf import csrf_exempt

from .models import Order

COUPONS = {"WELCOME5": 5.0, "SPRING10": 10.0}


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


@csrf_exempt
def create_order(request):
    form = request.POST
    order = Order(customer_id=form["customer_id"], unit_price=float(form["unit_price"]),
                  quantity=int(form["quantity"]), email=form["email"])
    order.total = price(order)
    if form.get("coupon"):
        order.total = max(0.0, order.total - coupon_value(form["coupon"]))
    order.save()
    return JsonResponse({"id": order.id, "total": order.total})


class RecentOrders(View):
    def get(self, request):
        recent = Order.objects.order_by("-id")
        vip = recent.filter(customer_id__startswith="VIP")
        queries_before = len(connection.queries)
        page = list(recent[:5])
        return JsonResponse({"orders": [order.id for order in page], "queries": len(connection.queries) - queries_before,
                             "queries_so_far": len(connection.queries)})
