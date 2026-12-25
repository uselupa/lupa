# Guide: try Lupa on a FastAPI app

This takes about ten minutes and uses the small FastAPI service in
[lupa-examples](https://github.com/uselupa/lupa-examples/tree/main/fastapi-demo). It has a bug on
purpose: VIP customers get far too much discount. You will find it by watching the running service,
without adding a print line. The same steps work on your own FastAPI app; see the end.

You need Python 3.12 or newer, a JDK 17 or newer for the server, and the package from the
[latest release](https://github.com/uselupa/lupa/releases/latest): `lupa-server.jar` and the folder
`lupa-agent/`.

## 1. Start the server

Get the example first, so that the server can show its code:

```bash
git clone https://github.com/uselupa/lupa-examples
java -jar lupa-server.jar --sources lupa-examples/fastapi-demo
```

`--sources` is the folder with the code of your application. Without it Lupa works too, but shows
line numbers and function names instead of the code.

It prints a setup code and the line that connects an application, with its key. Open
http://127.0.0.1:7400 in a browser and create your account with the setup code.

Before you capture anything, open Settings and list the names to hide (`password`, `token`,
`email`, `authorization`). The list starts empty on purpose: you decide what is sensitive.

## 2. Start the service through Lupa

```bash
cd lupa-examples/fastapi-demo
pip install fastapi uvicorn

/path/to/lupa-agent/lupa login --server http://127.0.0.1:7400 --key THE-KEY-THE-SERVER-PRINTED
/path/to/lupa-agent/lupa run --app orders uvicorn main:app --port 8000
```

`lupa login` is needed once per machine. `lupa run` is your usual command with `lupa run` in front;
`--app orders` is the name the application gets in the web screen. Several workers work too:
`lupa run --app orders uvicorn main:app --workers 4` connects each worker, and a watch reaches all
of them.

## 3. Watch the endpoint

In the web screen, open the application `orders`, search for the module `main` and open it.
Drag over the lines of `create_order`, from `total = price(order)` to `return {"id": ...}`,
and press Watch.

Now make that code run:

```bash
curl -X POST localhost:8000/orders -H 'content-type: application/json' \
     -d '{"customer_id": "VIP-7", "unit_price": 40, "quantity": 5, "email": "a@example.com"}'
```

Choose the run on the right. You see the request body as the `order` value, the header value
`authorization` hidden as `***` if you listed it in step 1, and the total. The order is 5 pieces at
40, so you would expect 200 minus the discount. Step into `price`: watch its lines too and call
the endpoint again. The discount line multiplies by the quantity, which is the bug.

## 4. Catch the error that does not say enough

Press "Watch every error in this class" on `main` and send an order with a coupon that does not exist:

```bash
curl -X POST localhost:8000/orders -H 'content-type: application/json' \
     -d '{"customer_id": "A-1", "unit_price": 10, "quantity": 1, "email": "a@example.com", "coupon": "WELC0ME5"}'
```

The answer only says `unknown coupon`. Lupa shows the exception with the variables of each
function it passed through, including `code="WELC0ME5"`: a zero instead of an O.

## On your own FastAPI app

Put `lupa run` in front of the command you already start it with (`uvicorn`, `gunicorn -k
uvicorn.workers.UvicornWorker`, `fastapi run`). Start the
server with `--sources` and the folder of your code. Search for the module of your router instead of
`main`. Both `async def` and plain `def` endpoints can be watched. A watch stops after ten minutes
or after 1,000 captures on a line, and removing it restores the original code.

If something does not work, open an issue and say which command you used and what the program
printed.
