package demo;

public class Order {
    final long id;
    final String customerId;
    final double unitPrice;
    final int quantity;

    Order(long id, String customerId, double unitPrice, int quantity) {
        this.id = id;
        this.customerId = customerId;
        this.unitPrice = unitPrice;
        this.quantity = quantity;
    }
}
