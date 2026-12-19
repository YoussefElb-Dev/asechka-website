package app.asechka.android;

/** Runnable on a host JDK as well as in the Android test APK. No device or service required. */
public final class DailyBehaviorChecks {
  private static void check(boolean condition, String message) {
    if (!condition) throw new AssertionError(message);
  }

  public static void main(String[] args) {
    check(Dates.instantOrZero("bad") == 0, "Ignore malformed optional timestamps");
    check(Dates.instantOrZero("") == 0, "An absent date is not a crash");
    check(Dates.instant("2026-11-01T01:30:00-05:00") - Dates.instant("2026-11-01T01:30:00-04:00")
        == 3600000L, "Distinguish repeated Eastern hours");
    check(Dates.nextBirthday(2, 29, Dates.day("2023-12-31")) == Dates.day("2024-02-29"),
        "Rebuild a leap birthday in the target year, not from a normalized March date");
    System.out.println("Daily behavior checks passed");
  }
}
