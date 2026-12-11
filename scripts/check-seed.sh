#!/bin/sh
# Checks that `Seed` invents rows for the ids stored requests used, without touching existing rows.
set -eu
cd "$(dirname "$0")/.."
H2=$(find "$HOME/.m2" -name 'h2-2.2.224.jar' | head -1)
[ -n "$H2" ] || { echo "SKIP: no H2 jar"; exit 0; }
T=build/seed-check; rm -rf $T; mkdir -p $T
cat > $T/mock.py <<'PY'
import http.server, json
Q=[{"sql":"select name from items where id = ?"},{"sql":"select o.total from orders o where o.id = ?"}]
R=[{"path":"/orders/7"},{"path":"/orders/3"},{"path":"/health"}]
class H(http.server.BaseHTTPRequestHandler):
    def do_GET(s):
        if s.headers.get("Authorization")!="Bearer T": s.send_response(401); s.end_headers(); return
        d=Q if "queries" in s.path else R
        s.send_response(200); s.end_headers(); s.wfile.write("\n".join(json.dumps(x) for x in d).encode())
    def log_message(*a): pass
http.server.HTTPServer(("127.0.0.1",7998),H).serve_forever()
PY
python3 $T/mock.py & MOCK=$!
trap 'kill $MOCK 2>/dev/null' EXIT
cat > $T/Init.java <<'JV'
import java.sql.*;
public class Init { public static void main(String[] a) throws Exception { try (Connection c = DriverManager.getConnection("jdbc:h2:file:" + a[0]); Statement s = c.createStatement()) {
 if (a.length > 1) { ResultSet r = s.executeQuery("select (select count(*) from customers), (select count(*) from orders), (select count(*) from items), (select email from customers)"); r.next(); System.out.println(r.getInt(1) + " " + r.getInt(2) + " " + r.getInt(3) + " " + r.getString(4)); return; }
 s.execute("create table customers(id bigint primary key, email varchar(80) not null)");
 s.execute("create table orders(id bigint primary key, customer_id bigint not null references customers(id), total decimal(10,2) not null)");
 s.execute("create table items(id bigint primary key, order_id bigint not null references orders(id), name varchar(30) not null)");
 s.execute("insert into customers values (1,'kept@x.com')"); }}}
JV
javac -d $T $T/Init.java 2>&1 | grep -v "^Picked" || true
java -cp $T:$H2 Init "$PWD/$T/db" 2>&1 | grep -v "^Picked" || true
S="java -cp build/server:$H2 dev.lupa.server.seed.Seed --server http://127.0.0.1:7998 --token T --app orders --jdbc jdbc:h2:file:$PWD/$T/db"
sleep 1
$S 2>&1 | grep -q "Would add 8 rows" || { echo "FAIL: dry run"; exit 1; }
[ "$(java -cp $T:$H2 Init "$PWD/$T/db" show 2>&1 | grep -v '^Picked')" = "1 0 0 kept@x.com" ] || { echo "FAIL: dry run wrote"; exit 1; }
$S --apply 2>&1 | grep -q "Add --confirm-test-database" || { echo "FAIL: apply without confirm"; exit 1; }
$S --apply --confirm-test-database 2>&1 | grep -q "Added 8 rows" || { echo "FAIL: apply"; exit 1; }
[ "$(java -cp $T:$H2 Init "$PWD/$T/db" show 2>&1 | grep -v '^Picked')" = "1 2 6 kept@x.com" ] || { echo "FAIL: rows"; exit 1; }
$S --apply --confirm-test-database 2>&1 | grep -q "Added 0 rows" || { echo "FAIL: second run added rows"; exit 1; }
echo "OK: seed invented 8 rows for ids 7 and 3, wrote nothing without --apply and confirmation, kept the existing customer, and did nothing the second time"
