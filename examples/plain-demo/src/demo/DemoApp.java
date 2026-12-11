package demo;

/** Tiny stand-in for a long-running service: it processes one order every two seconds. */
public class DemoApp {

    public static void main(String[] args) throws InterruptedException {
        OrderService service = new OrderService();
        CouponService coupons = new CouponService();
        String[] customers = {"C-1001", "VIP-7", "C-1002", "VIP-9"};
        System.out.println("demo started, pid " + ProcessHandle.current().pid());
        for (long id = 1; ; id++) {
            String customer = customers[(int) (id % customers.length)];
            Order order = new Order(id, customer, 40.0, (int) (id % 4) + 1);
            try {
                double total = service.process(order);
                if (id % 3 == 0) {
                    // every third order carries a coupon; every sixth one was typed with a letter O
                    total = coupons.apply(order, total, id % 6 == 0 ? " spring1O " : "welcome5");
                }
                System.out.println("order " + id + " charged " + (total < 0 ? "NEGATIVE AMOUNT" : "ok"));
            } catch (RuntimeException failure) {
                System.out.println("order " + id + " failed: " + failure.getMessage());
            }
            Thread.sleep(2000);
        }
    }
}
