package edge;

import java.util.ArrayList;
import java.util.LinkedList;
import java.util.List;
import java.util.function.Supplier;

/**
 * Methods with the bytecode shapes that are hardest to instrument: reused slots, wide values,
 * nested handlers, finally blocks, locks, switches, lambdas, recursion and static code.
 * Each round calls all of them and prints one line, so a wrong result is easy to spot.
 */
public class EdgeCases {

    private int rounds;
    private final Object lock = new Object();

    public static void main(String[] args) throws InterruptedException {
        EdgeCases cases = new EdgeCases();
        System.out.println("edge cases started, pid " + ProcessHandle.current().pid());
        for (int round = 1; ; round++) {
            System.out.println("round " + round + " " + cases.round(round));
            Thread.sleep(1000);
        }
    }

    String round(int round) {
        rounds++;
        StringBuilder out = new StringBuilder();
        out.append(call(() -> String.valueOf(reusedSlots(round))));
        out.append(' ').append(call(() -> String.valueOf(wide(round, 2.5, 7L))));
        out.append(' ').append(call(() -> handled(round)));
        out.append(' ').append(call(() -> withFinally(round)));
        out.append(' ').append(call(() -> locked(round)));
        out.append(' ').append(call(() -> switched(round % 4)));
        out.append(' ').append(call(() -> String.valueOf(recursive(3, round))));
        out.append(' ').append(call(() -> String.valueOf(staticHelper(round, "s"))));
        out.append(' ').append(call(() -> merged(round).getClass().getSimpleName()));
        return out.toString();
    }

    private static String call(Supplier<String> body) {
        try {
            return body.get();
        } catch (RuntimeException failure) {
            return "!" + failure.getClass().getSimpleName();
        }
    }

    /** The compiler reuses one slot for an int, then a String, then a long. */
    int reusedSlots(int round) {
        int total = 0;
        for (int i = 0; i < 3; i++) {
            int square = i * i;
            total += square;
        }
        {
            String label = "r" + round;
            total += label.length();
        }
        {
            long big = round * 1_000_000_007L;
            total += (int) (big % 10);
        }
        if (round % 5 == 0) {
            throw new IllegalStateException("reused slots, round " + round);
        }
        return total;
    }

    double wide(int round, double factor, long offset) {
        long shifted = round + offset;
        double scaled = shifted * factor;
        float small = (float) scaled / 3;
        if (round % 4 == 0) {
            int[] none = new int[0];
            return none[round]; // ArrayIndexOutOfBoundsException
        }
        return scaled + small;
    }

    /** Catches its own exception: nothing leaves the method, so nothing should be reported. */
    String handled(int round) {
        try {
            Object text = round % 2 == 0 ? "even" : Integer.valueOf(round);
            return ((String) text).toUpperCase();
        } catch (ClassCastException expected) {
            String reason = expected.getClass().getSimpleName();
            return "caught-" + reason.length();
        }
    }

    String withFinally(int round) {
        List<String> steps = new ArrayList<>();
        try {
            steps.add("try");
            if (round % 3 == 0) {
                throw new UnsupportedOperationException("finally path");
            }
            return "ok" + steps.size();
        } finally {
            steps.add("finally");
            rounds += 0;
        }
    }

    String locked(int round) {
        synchronized (lock) {
            String state = "locked" + round;
            if (round % 7 == 0) {
                throw new IllegalArgumentException(state);
            }
            return state.substring(0, 6);
        }
    }

    String switched(int key) {
        String name;
        switch (key) {
            case 0: name = "zero"; break;
            case 1: name = "one"; break;
            case 2: {
                char letter = 't';
                name = letter + "wo";
                break;
            }
            default: throw new IllegalStateException("no case for " + key);
        }
        return name;
    }

    int recursive(int depth, int round) {
        int here = depth * 10;
        if (depth == 0) {
            if (round % 6 == 0) {
                throw new ArithmeticException("bottom of recursion");
            }
            return 1;
        }
        return here + recursive(depth - 1, round);
    }

    static long staticHelper(int round, String tag) {
        boolean flag = round % 2 == 0;
        byte small = (byte) round;
        short medium = (short) (round * 2);
        char letter = tag.charAt(0);
        if (round % 8 == 0) {
            Object nothing = null;
            return nothing.hashCode(); // NullPointerException
        }
        return (flag ? 1 : 0) + small + medium + letter;
    }

    /** Two branches leave different list classes in one variable; the frames must merge them. */
    List<String> merged(int round) {
        List<String> list;
        if (round % 2 == 0) {
            list = new ArrayList<>();
        } else {
            list = new LinkedList<>();
        }
        list.add("x");
        if (round % 9 == 0) {
            list.get(5); // IndexOutOfBoundsException
        }
        return list;
    }
}
