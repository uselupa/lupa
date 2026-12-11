package demo;

public class OrderService {

    private int processed;

    /** Returns the amount to charge. Orders of three or more items should get 10% off. */
    public double process(Order order) {
        double subtotal = order.unitPrice * order.quantity;
        double discount = 0;
        if (order.quantity >= 3) {
            discount = subtotal * 0.10;
        }
        if (order.customerId.startsWith("VIP")) {
            discount = discount + subtotal * 0.10 * order.quantity; // bug: multiplies by quantity
        }
        double total = subtotal - discount;
        processed++;
        return total;
    }
}
