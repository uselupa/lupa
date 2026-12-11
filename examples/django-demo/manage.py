#!/usr/bin/env python
"""A small Django project with the two faults of the other demos.

    python manage.py migrate --run-syncdb
    python manage.py runserver 8001
    curl -X POST localhost:8001/orders/ -d customer_id=VIP-7 -d unit_price=40 -d quantity=5 -d email=a@example.com
"""
import os
import sys

if __name__ == "__main__":
    os.environ.setdefault("DJANGO_SETTINGS_MODULE", "shopsite.settings")
    from django.core.management import execute_from_command_line
    execute_from_command_line(sys.argv)
