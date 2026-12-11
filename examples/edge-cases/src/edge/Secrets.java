package edge;

/**
 * Holds values that must never appear in captured output. The check script watches this class,
 * sets a log point in it, and then searches everything the agent produced for the secrets below.
 */
public class Secrets {

    static final String PASSWORD = "hunter2-do-not-log";
    static final String API_KEY = "sk_live_9f8e7d6c5b4a";
    static final String CARD = "4111 1111 1111 1111";
    static final String JWT = "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiJsdXBhIn0.c2lnbmF0dXJlLWJ5dGVz";
    static final String IBAN = "AZ21NABZ00000000137010001944";
    static final String PHONE = "+994 50 555 01 23";

    static class Account {
        final String owner = "Aysel";
        final String password = PASSWORD;
        final String apiKey = API_KEY;
        final String card_number = CARD;
        final String iban = IBAN;
        final String clientPhone = PHONE;
        final String shippingCity = "Baku";
        final String localNumber = "0505550199";
    }

    public static void main(String[] args) throws InterruptedException {
        Secrets secrets = new Secrets();
        System.out.println("secrets started, pid " + ProcessHandle.current().pid());
        for (int round = 1; ; round++) {
            try {
                System.out.println("round " + round + " " + secrets.login(new Account(), PASSWORD, round));
            } catch (RuntimeException failure) {
                System.out.println("round " + round + " failed");
            }
            Thread.sleep(1000);
        }
    }

    String login(Account account, String password, int round) {
        String token = JWT;
        String header = "Authorization: Bearer " + API_KEY;
        String note = "customer paid with card " + CARD + " yesterday";
        String shippingCity = account.shippingCity;
        String key = "leak-test@example.com"; // personal data under a name no list would contain
        String contact = PHONE;
        int attempts = round;
        if (round % 2 == 0) {
            throw new IllegalStateException("login failed, sent " + header + " for card " + CARD);
        }
        return shippingCity + attempts + token.length() + note.length() + key.length() + contact.length();
    }
}
