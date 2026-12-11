package springdemo;

import java.util.concurrent.atomic.AtomicInteger;

import org.springframework.scheduling.annotation.Scheduled;
import org.springframework.stereotype.Service;

/** Books a slot once a second, so there is always something to watch. */
@Service
public class BookingService {

    private final AtomicInteger counter = new AtomicInteger();

    @Scheduled(fixedRate = 1000)
    public void tick() {
        int number = counter.incrementAndGet();
        try {
            book(number, number % 4 == 0 ? "" : "salon-" + (number % 3));
        } catch (IllegalArgumentException refused) {
            // the demo goes on
        }
    }

    int book(int bookingId, String salon) {
        if (salon.isEmpty()) {
            throw new IllegalArgumentException("no salon for booking " + bookingId);
        }
        int price = 20 + bookingId % 5 * 10;
        return price;
    }
}
