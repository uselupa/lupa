package bench;

import java.util.Arrays;

/**
 * Measures what Lupa costs on a hot path. It calls one small method many millions of times and
 * prints the median time per call. scripts/bench.sh runs it in several set-ups and compares them.
 * The first argument is how many seconds to wait before measuring, so that probes can be set.
 */
public class Bench {

    static final class Order {
        final long id;
        final int quantity;
        final double unitPrice;
        final String customer;

        Order(long id, int quantity, double unitPrice, String customer) {
            this.id = id;
            this.quantity = quantity;
            this.unitPrice = unitPrice;
            this.customer = customer;
        }
    }

    private long checksum;

    public static void main(String[] args) throws InterruptedException {
        int wait = args.length > 0 ? Integer.parseInt(args[0]) : 0;
        Bench bench = new Bench();
        Order[] orders = new Order[1024];
        for (int i = 0; i < orders.length; i++) {
            orders[i] = new Order(i, 1 + i % 7, 9.5 + i % 13, i % 5 == 0 ? "VIP-" + i : "C-" + i);
        }
        bench.run(orders, 2_000_000); // load the class and warm up before anything is set
        System.out.println("ready, pid " + ProcessHandle.current().pid());
        Thread.sleep(wait * 1000L);
        for (int i = 0; i < 5; i++) {
            bench.run(orders, 5_000_000);
        }
        int calls = 20_000_000;
        double[] nanos = new double[9];
        for (int round = 0; round < nanos.length; round++) {
            long start = System.nanoTime();
            bench.run(orders, calls);
            nanos[round] = (System.nanoTime() - start) / (double) calls;
        }
        Arrays.sort(nanos);
        System.out.printf("RESULT median %.2f ns/call  fastest %.2f  slowest %.2f  checksum %d%n",
                nanos[nanos.length / 2], nanos[0], nanos[nanos.length - 1], bench.checksum);
    }

    void run(Order[] orders, int calls) {
        long sum = 0;
        for (int i = 0; i < calls; i++) {
            sum += price(orders[i & 1023], i);
        }
        checksum += sum;
    }

    /** The method under measurement: a little arithmetic and a branch, like much business code. */
    long price(Order order, int i) {
        double subtotal = order.unitPrice * order.quantity;
        double discount = order.quantity >= 3 ? subtotal * 0.10 : 0;
        if (order.customer.charAt(0) == 'V') {
            discount += subtotal * 0.05;
        }
        long cents = Math.round((subtotal - discount) * 100);
        return cents + (i & 3);
    }
}
