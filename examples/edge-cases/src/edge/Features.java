package edge;

import java.util.AbstractList;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * Exercises conditions, value paths, collection contents, the per-second limit and constructors.
 * Each round prints one line that also says how often the "lazy" collection was touched, which
 * must stay zero: Lupa may never read a collection it does not know.
 */
public class Features {

    enum Status { NEW, PAID }

    static class Item {
        final String sku;
        final double price;

        Item(String sku, double price) {
            this.sku = sku;
            this.price = price;
        }
    }

    static class Cart {
        final List<Item> items = new ArrayList<>();
        final Map<String, Object> attributes = new LinkedHashMap<>();
        final int[] counts = {1, 2, 3};
        Status status;
        String note;

        Cart(int size) {
            if (size < 0) {
                throw new IllegalArgumentException("negative size " + size);
            }
            for (int i = 0; i < size; i++) {
                items.add(new Item("sku-" + i, 10.0 * (i + 1)));
            }
            status = size % 2 == 0 ? Status.PAID : Status.NEW;
            attributes.put("channel", "web");
            attributes.put("password", "pw-do-not-show");
            note = "size=" + size;
        }
    }

    /** Stands in for a lazily loaded collection: reading it has a visible side effect. */
    static class Lazy extends AbstractList<String> {
        static int touched;

        @Override
        public String get(int index) {
            touched++;
            return "loaded";
        }

        @Override
        public int size() {
            touched++;
            return 3;
        }
    }

    public static void main(String[] args) throws InterruptedException {
        Features features = new Features();
        System.out.println("features started, pid " + ProcessHandle.current().pid());
        for (int round = 1; ; round++) {
            double total = features.total(new Cart(round % 5), round);
            String failed = "";
            if (round % 4 == 0) {
                try {
                    new Cart(-round);
                } catch (IllegalArgumentException expected) {
                    failed = " cart-failed";
                }
            }
            int ticks = 0;
            for (int i = 0; i < 200; i++) {
                ticks += features.tick(i);
            }
            System.out.println("round " + round + " total=" + total + " ticks=" + ticks + failed + " lazyTouched=" + Lazy.touched);
            Thread.sleep(1000);
        }
    }

    double total(Cart cart, int round) {
        Lazy lazy = new Lazy();
        double sum = 0;
        for (Item item : cart.items) {
            sum += item.price;
        }
        int size = cart.items.size();
        return sum + size + (lazy == null ? 1 : 0);
    }

    int tick(int i) {
        int doubled = i * 2;
        return doubled;
    }
}
