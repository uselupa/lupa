package demo;

import java.util.Map;

/** Takes a coupon's value off an amount. Unknown codes are rejected. */
public class CouponService {

    private final Map<String, Double> coupons = Map.of("WELCOME5", 5.0, "SPRING10", 10.0);

    public double apply(Order order, double amount, String code) {
        String normalized = code.trim().toUpperCase();
        double value = lookup(normalized);
        double result = amount - value;
        return result < 0 ? 0 : result;
    }

    private double lookup(String code) {
        Double value = coupons.get(code);
        if (value == null) {
            throw new IllegalArgumentException("unknown coupon"); // the message does not say which one
        }
        return value;
    }
}
