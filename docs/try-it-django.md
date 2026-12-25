# Guide: try Lupa on a Django app

This takes about ten minutes and uses the small Django project in
[lupa-examples](https://github.com/uselupa/lupa-examples/tree/main/django-demo). It has a bug on
purpose: VIP customers get far too much discount. You will find it by watching the running view,
without adding a print line. The same steps work on your own Django project; see the end.

You need Python 3.12 or newer, a JDK 17 or newer for the server, and the package from the
[latest release](https://github.com/uselupa/lupa/releases/latest): `lupa-server.jar` and the folder
`lupa-agent/`.

## 1. Start the server

Get the example first, so that the server can show its code:

```bash
git clone https://github.com/uselupa/lupa-examples
java -jar lupa-server.jar --sources lupa-examples/django-demo
```

`--sources` is the folder with the code of your application. Without it Lupa works too, but shows
line numbers and function names instead of the code.

It prints a setup code and the line that connects an application, with its key. Open
http://127.0.0.1:7400 in a browser and create your account with the setup code.

Before you capture anything, open Settings and list the names to hide (`password`, `email`,
`sessionid`, `authorization`). The list starts empty on purpose: you decide what is sensitive.

## 2. Start the project through Lupa

```bash
cd lupa-examples/django-demo
pip install django
python manage.py migrate --run-syncdb

/path/to/lupa-agent/lupa login --server http://127.0.0.1:7400 --key THE-KEY-THE-SERVER-PRINTED
/path/to/lupa-agent/lupa run --app shop python manage.py runserver 8000
```

`lupa login` is needed once per machine. `lupa run` is your usual command with `lupa run` in front;
`--app shop` is the name the application gets in the web screen. The reloading development server
works. So does gunicorn with several workers: `lupa run --app shop gunicorn shopsite.wsgi -w 2`.
Django loads a view when the first request reaches it, so send one request before looking for the
module in the web screen.

## 3. Watch the view

```bash
curl -X POST localhost:8000/orders/ -d 'customer_id=VIP-7&unit_price=40&quantity=5&email=a@example.com'
```

In the web screen, open the application `shop`, search for the module `orders.views` and open it.
Drag over the lines of `create_order` (from `form = request.POST` to the `return`) and press Watch.
Send the same request again and choose the run on the right. You see the request (method and path),
the form values, and the `Order` object with its fields. Fields you listed in step 1 show as `***`.
Watch the lines of `price` in the same way: the discount line multiplies by the quantity, which is
the bug.

A query set is shown without being run, so watching a view never adds a database query.

## 4. Catch the error that does not say enough

Press "Watch every error in this class" on `orders.views` and send a coupon that does not exist:

```bash
curl -X POST localhost:8000/orders/ -d 'customer_id=A-1&unit_price=10&quantity=1&email=a@example.com&coupon=WELC0ME5'
```

The server only says `KeyError: 'unknown coupon'`. Lupa shows the exception with the variables of
each function it passed through, including `code="WELC0ME5"`: a zero instead of an O.

## On your own Django project

Put `lupa run` in front of the command you already start it with. Start the
server with `--sources` and the folder of your code. Search for the module of the view
instead of `orders.views`. A watch stops after ten minutes or after 1,000 captures on a line, and
removing it restores the original code.

If something does not work, open an issue and say which command you used and what the program
printed.
