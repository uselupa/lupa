from django.db import models


class Order(models.Model):
    customer_id = models.CharField(max_length=40)
    unit_price = models.FloatField()
    quantity = models.IntegerField()
    email = models.CharField(max_length=120)
    total = models.FloatField(default=0)
