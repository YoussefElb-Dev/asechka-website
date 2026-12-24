package app.asechka.android;

import android.app.*;
import android.appwidget.*;
import android.content.*;
import android.graphics.*;
import android.net.Uri;
import android.os.*;
import android.view.View;
import android.widget.RemoteViews;
import java.io.*;
import java.text.*;
import java.util.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicBoolean;
import org.json.*;

/** Ten matching native widget families with glassmorphic themes, partner mood, full Time & Mood, and custom zoomable/positionable photo backdrops. */
public class UniverseWidgets extends AppWidgetProvider {
  public static class Quote extends UniverseWidgets {}

  public static class YourHearts extends UniverseWidgets {}

  public static class BothHearts extends UniverseWidgets {}

  public static class Today extends UniverseWidgets {}

  public static class Together extends UniverseWidgets {}

  public static class Streak extends UniverseWidgets {}

  public static class PartnerMood extends UniverseWidgets {}

  public static class LoveJar extends UniverseWidgets {}

  public static class MomentSong extends UniverseWidgets {}

  public static class Milestone extends UniverseWidgets {}

  static final Class<?>[] TYPES = {
    Quote.class,
    YourHearts.class,
    BothHearts.class,
    Today.class,
    Together.class,
    Streak.class,
    PartnerMood.class,
    LoveJar.class,
    MomentSong.class,
    Milestone.class
  };
  static final String[] TITLES = {
    "Words to keep",
    "Your little hearts",
    "Hearts, from us both",
    "A little love today",
    "Our time together",
    "Our shared streak",
    "How they’re feeling",
    "Pinned Love Jar",
    "Song of the moment",
    "Our next milestone"
  };
  private static final String[] SUBTITLES = {
    "Daily note",
    "All-time love",
    "Side by side",
    "Eastern day",
    "Time & mood",
    "Keep the flame",
    "Partner mood",
    "From our jar",
    "On repeat",
    "Countdown"
  };
  private static final String[] ICONS = {"❝", "♡", "♡", "☀", "∞", "✦", "♡", "✉", "♪", "✧"};
  private static final int[] SURFACE_DRAWABLES = {
    R.drawable.widget_surface_0,
    R.drawable.widget_surface_1,
    R.drawable.widget_surface_2,
    R.drawable.widget_surface_3,
    R.drawable.widget_surface_4,
    R.drawable.widget_surface_5,
    R.drawable.widget_surface_6,
    R.drawable.widget_surface_7,
    R.drawable.widget_surface_8,
    R.drawable.widget_surface_9
  };
  private static final int[] LIGHT_ACCENTS = {
    0xff6c56b8,
    0xff9e488e,
    0xff6b5cb5,
    0xff5666c4,
    0xff6052ba,
    0xff7a52b4,
    0xffb8447e,
    0xff92589e,
    0xff5c56c0,
    0xff6654b8
  };
  private static final TimeZone EASTERN_TZ = TimeZone.getTimeZone("America/New_York");
  private static final ExecutorService worker = Executors.newSingleThreadExecutor();
  private static String previous = "";
  private static final AtomicBoolean queued = new AtomicBoolean();
  private static final AtomicBoolean dirty = new AtomicBoolean();

  @Override
  public void onUpdate(Context c, AppWidgetManager manager, int[] ids) {
    SyncJob.schedule(c);
    refreshFromReceiver(c);
  }

  @Override
  public void onEnabled(Context c) {
    SyncJob.schedule(c);
    refreshFromReceiver(c);
  }

  @Override
  public void onAppWidgetOptionsChanged(
      Context c, AppWidgetManager manager, int id, Bundle options) {
    refreshFromReceiver(c);
  }

  private void refreshFromReceiver(Context context) {
    PendingResult pending = goAsync();
    Context c = context.getApplicationContext();
    worker.execute(
        () -> {
          try {
            previous = "";
            render(c);
          } catch (Exception error) {
            android.util.Log.w("AsechkaWidget", "Widget snapshot unavailable");
          } finally {
            if (pending != null) pending.finish();
          }
        });
  }

  static void updateAll(Context context) {
    Context c = context.getApplicationContext();
    dirty.set(true);
    if (!queued.compareAndSet(false, true)) return;
    worker.execute(
        () -> {
          dirty.set(false);
          try {
            render(c);
          } catch (Exception e) {
            android.util.Log.w("AsechkaWidget", "Widget snapshot unavailable");
          } finally {
            queued.set(false);
            if (dirty.get()) updateAll(c);
          }
        });
  }

  // MARK: - Custom Widget Background Photos, Zoom/Pan Framing & Readability Overlay

  private static String frameKey(int kind) {
    return kind < 0 ? "all" : String.valueOf(kind);
  }

  private static File bgFile(Context c, int kind) {
    return new File(c.getFilesDir(), kind < 0 ? "widget_bg_all.jpg" : "widget_bg_" + kind + ".jpg");
  }

  private static File resolveBgFile(Context c, int kind) {
    File specific = bgFile(c, kind);
    if (specific.exists() && specific.length() > 0) return specific;
    File shared = bgFile(c, -1);
    if (shared.exists() && shared.length() > 0) return shared;
    return null;
  }

  static boolean hasExactBackground(Context c, int kind) {
    File f = bgFile(c, kind);
    return f.exists() && f.length() > 0;
  }

  static boolean hasAnyBackground(Context c) {
    if (hasExactBackground(c, -1)) return true;
    for (int i = 0; i < TYPES.length; i++) if (hasExactBackground(c, i)) return true;
    return false;
  }

  static int getDimMode(Context c) {
    return c.getSharedPreferences("preferences", Context.MODE_PRIVATE).getInt("widget_bg_dim", 1);
  }

  static void setDimMode(Context c, int mode) {
    int clamped = Math.max(0, Math.min(2, mode));
    SharedPreferences prefs = c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
    int rev = prefs.getInt("widget_bg_rev", 0) + 1;
    prefs.edit().putInt("widget_bg_dim", clamped).putInt("widget_bg_rev", rev).apply();
    previous = "";
    updateAll(c);
  }

  /** Returns [scale (1..3), offsetX (-1..1), offsetY (-1..1)] for the exact target (-1 = all). */
  static float[] getExactFrame(Context c, int kind) {
    SharedPreferences prefs = c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
    String key = frameKey(kind);
    float scale = Math.max(1f, Math.min(3f, prefs.getFloat("widget_bg_scale_" + key, 1f)));
    float ox = Math.max(-1f, Math.min(1f, prefs.getFloat("widget_bg_ox_" + key, 0f)));
    float oy = Math.max(-1f, Math.min(1f, prefs.getFloat("widget_bg_oy_" + key, 0f)));
    return new float[] {scale, ox, oy};
  }

  private static float[] resolveFrame(Context c, int kind) {
    if (hasExactBackground(c, kind)) return getExactFrame(c, kind);
    if (hasExactBackground(c, -1)) return getExactFrame(c, -1);
    return new float[] {1f, 0f, 0f};
  }

  static void setFrame(Context c, int kind, float scale, float ox, float oy) {
    SharedPreferences prefs = c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
    String key = frameKey(kind);
    int rev = prefs.getInt("widget_bg_rev", 0) + 1;
    prefs.edit()
        .putFloat("widget_bg_scale_" + key, Math.max(1f, Math.min(3f, scale)))
        .putFloat("widget_bg_ox_" + key, Math.max(-1f, Math.min(1f, ox)))
        .putFloat("widget_bg_oy_" + key, Math.max(-1f, Math.min(1f, oy)))
        .putInt("widget_bg_rev", rev)
        .apply();
    previous = "";
    updateAll(c);
  }

  static boolean saveBackground(Context c, Uri uri, int kind) throws Exception {
    Bitmap decoded = Photos.decode(c, uri);
    if (decoded == null) return false;
    try {
      int maxEdge = 960;
      float scale = Math.min(1f, (float) maxEdge / Math.max(decoded.getWidth(), decoded.getHeight()));
      int w = Math.max(1, Math.round(decoded.getWidth() * scale));
      int h = Math.max(1, Math.round(decoded.getHeight() * scale));
      Bitmap scaled = (w == decoded.getWidth() && h == decoded.getHeight())
          ? decoded
          : Bitmap.createScaledBitmap(decoded, w, h, true);
      File target = bgFile(c, kind);
      File tmp = new File(c.getFilesDir(), target.getName() + ".tmp");
      try (FileOutputStream out = new FileOutputStream(tmp)) {
        scaled.compress(Bitmap.CompressFormat.JPEG, 84, out);
      }
      if (scaled != decoded) scaled.recycle();
      if (target.exists()) target.delete();
      if (!tmp.renameTo(target)) throw new IOException("Could not save widget background");
      SharedPreferences prefs = c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
      String key = frameKey(kind);
      int rev = prefs.getInt("widget_bg_rev", 0) + 1;
      prefs.edit()
          .putFloat("widget_bg_scale_" + key, 1f)
          .putFloat("widget_bg_ox_" + key, 0f)
          .putFloat("widget_bg_oy_" + key, 0f)
          .putString("widget_bg_owner_" + key, "local")
          .putInt("widget_bg_rev", rev)
          .apply();
      previous = "";
      updateAll(c);
      return true;
    } finally {
      decoded.recycle();
    }
  }

  static void clearBackground(Context c, int kind) {
    File target = bgFile(c, kind);
    if (target.exists()) target.delete();
    SharedPreferences prefs = c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
    String key = frameKey(kind);
    int rev = prefs.getInt("widget_bg_rev", 0) + 1;
    prefs.edit()
        .remove("widget_bg_scale_" + key)
        .remove("widget_bg_ox_" + key)
        .remove("widget_bg_oy_" + key)
        .remove("widget_bg_owner_" + key)
        .putInt("widget_bg_rev", rev)
        .apply();
    previous = "";
    updateAll(c);
  }

  static Bitmap loadThumbnail(Context c, int kind) {
    File file = bgFile(c, kind);
    if (!file.exists() || file.length() == 0) return null;
    BitmapFactory.Options opts = new BitmapFactory.Options();
    opts.inSampleSize = 2;
    return BitmapFactory.decodeFile(file.getPath(), opts);
  }

  static Bitmap loadExactSourceBitmap(Context c, int kind) {
    File file = bgFile(c, kind);
    if (!file.exists() || file.length() == 0) return null;
    return BitmapFactory.decodeFile(file.getPath());
  }

  // MARK: - Server sync so a picked backdrop follows us to the other phone

  private static String targetKey(int kind) {
    return kind < 0 ? "all" : String.valueOf(kind);
  }

  private static JSONObject framePayload(Context c, int kind) throws JSONException {
    float[] frame = getExactFrame(c, kind);
    return new JSONObject()
        .put("scale", frame[0])
        .put("offsetX", frame[1])
        .put("offsetY", frame[2]);
  }

  private static int dimValue(Context c) {
    return getDimMode(c) == 0 ? 24 : getDimMode(c) == 2 ? 58 : 42;
  }

  /** Uploads one backdrop (or its removal) so widgets on both phones stay identical. */
  static void uploadBackground(Context c, ApiClient api, int kind) {
    if (api == null || !api.canOpen() || !api.signedIn() || !api.connected()) return;
    try {
      JSONObject body =
          new JSONObject()
              .put("action", "setWidgetStyle")
              .put("actor", prefs(c).getString("person", "asnat"))
              .put("target", targetKey(kind))
              .put("dim", dimValue(c) / 100d);
      File file = bgFile(c, kind);
      if (file.exists() && file.length() > 0) {
        byte[] bytes = readFile(file);
        if (bytes != null && bytes.length > 20 && bytes.length <= 240000) {
          body.put("imageBase64", android.util.Base64.encodeToString(bytes, android.util.Base64.NO_WRAP));
          body.put("frame", framePayload(c, kind));
        }
      } else {
        body.put("clear", true);
      }
      api.post("/api/together", body);
    } catch (Exception ignored) {
    }
  }

  /** Applies the style saved by the other phone without discarding a photo picked here. */
  static void syncFromServer(Context c, ApiClient api) {
    if (api == null || !api.canOpen() || !api.signedIn() || !api.connected()) return;
    try {
      JSONObject data = api.cached("/api/together", false);
      JSONObject style = data == null ? null : data.optJSONObject("widgetStyle");
      if (style == null) return;
      int remoteRevision = style.optInt("revision", 0);
      SharedPreferences prefs = prefs(c);
      if (remoteRevision <= 0 || remoteRevision <= prefs.getInt("widget_style_remote_rev", 0)) return;
      String remoteActor = style.optString("actor", "");
      prefs.edit().putInt("widget_style_remote_rev", remoteRevision).apply();
      if (!remoteActor.isEmpty() && remoteActor.equals(prefs.getString("person", "asnat"))) return;
      double dim = style.optDouble("dim", 0.42);
      int dimMode = dim <= 0.31 ? 0 : dim >= 0.5 ? 2 : 1;
      prefs.edit().putInt("widget_bg_dim", dimMode).apply();
      boolean hasAll = style.optBoolean("hasAll", false);
      JSONArray kinds = style.optJSONArray("kinds");
      JSONObject frames = style.optJSONObject("frames");
      int rev = prefs.getInt("widget_bg_rev", 0) + 1;
      SharedPreferences.Editor editor = prefs.edit();
      if (!hasAll) {
        File shared = bgFile(c, -1);
        if (shared.exists() && !"local".equals(prefs.getString("widget_bg_owner_all", ""))) shared.delete();
        editor.remove("widget_bg_scale_all").remove("widget_bg_ox_all").remove("widget_bg_oy_all");
      }
      for (int kind = 0; kind < TYPES.length; kind++) {
        boolean present = kinds != null && containsInt(kinds, kind);
        if (!present) {
          File specific = bgFile(c, kind);
          if (specific.exists() && !"local".equals(prefs.getString("widget_bg_owner_" + kind, ""))) specific.delete();
        }
      }
      for (int kind = -1; kind < TYPES.length; kind++) {
        String target = targetKey(kind);
        boolean present = kind < 0 ? hasAll : (kinds != null && containsInt(kinds, kind));
        if (!present) continue;
        if ("local".equals(prefs.getString("widget_bg_owner_" + target, ""))) continue;
        byte[] downloaded = downloadBackground(api, remoteActor, target);
        if (downloaded == null || downloaded.length < 20) continue;
        File dest = bgFile(c, kind);
        File tmp = new File(c.getFilesDir(), dest.getName() + ".tmp");
        try (FileOutputStream out = new FileOutputStream(tmp)) {
          out.write(downloaded);
        }
        if (dest.exists()) dest.delete();
        if (!tmp.renameTo(dest)) continue;
        JSONObject frame = frames == null ? null : frames.optJSONObject(target);
        if (frame != null) {
          editor
              .putFloat("widget_bg_scale_" + target, (float) frame.optDouble("scale", 1))
              .putFloat("widget_bg_ox_" + target, (float) frame.optDouble("offsetX", 0))
              .putFloat("widget_bg_oy_" + target, (float) frame.optDouble("offsetY", 0));
        }
      }
      editor.putInt("widget_bg_rev", rev).apply();
      previous = "";
      updateAll(c);
    } catch (Exception ignored) {
    }
  }

  private static boolean containsInt(JSONArray list, int value) {
    for (int i = 0; i < list.length(); i++) {
      if (list.optInt(i, Integer.MIN_VALUE) == value) return true;
      String raw = list.optString(i, "");
      if (!raw.isEmpty() && String.valueOf(value).equals(raw)) return true;
    }
    return false;
  }

  private static byte[] downloadBackground(ApiClient api, String actor, String target)
      throws Exception {
    String who = actor.isEmpty() ? "asnat" : actor;
    return api.image(
        "/api/together?actor="
            + java.net.URLEncoder.encode(who, "UTF-8")
            + "&actorKnown=1&widgetBg="
            + java.net.URLEncoder.encode(target, "UTF-8"));
  }

  private static byte[] readFile(File file) {
    try (FileInputStream input = new FileInputStream(file)) {
      ByteArrayOutputStream out = new ByteArrayOutputStream();
      byte[] buffer = new byte[8192];
      int count;
      while ((count = input.read(buffer)) != -1) out.write(buffer, 0, count);
      return out.toByteArray();
    } catch (Exception ignored) {
      return null;
    }
  }

  private static SharedPreferences prefs(Context c) {
    return c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
  }

  /** Renders a rounded photo + zoom/pan + adaptive dark readability scrim. */
  static Bitmap renderFramedBitmap(
      Bitmap src, int targetW, int targetH, float radius, float userScale, float ox, float oy, int dimMode) {
    if (src == null || src.isRecycled()) return null;
    float clampedScale = Math.max(1f, Math.min(3f, userScale));
    float clampedOx = Math.max(-1f, Math.min(1f, ox));
    float clampedOy = Math.max(-1f, Math.min(1f, oy));
    Bitmap out = Bitmap.createBitmap(targetW, targetH, Bitmap.Config.ARGB_8888);
    Canvas canvas = new Canvas(out);
    Path clip = new Path();
    clip.addRoundRect(new RectF(0, 0, targetW, targetH), radius, radius, Path.Direction.CW);
    canvas.save();
    canvas.clipPath(clip);
    float baseScale = Math.max((float) targetW / src.getWidth(), (float) targetH / src.getHeight());
    float scale = baseScale * clampedScale;
    float drawW = src.getWidth() * scale;
    float drawH = src.getHeight() * scale;
    float maxPanX = Math.max(0f, (drawW - targetW) / 2f);
    float maxPanY = Math.max(0f, (drawH - targetH) / 2f);
    float dx = (targetW - drawW) / 2f + clampedOx * maxPanX;
    float dy = (targetH - drawH) / 2f + clampedOy * maxPanY;
    Paint imgPaint = new Paint(Paint.ANTI_ALIAS_FLAG | Paint.FILTER_BITMAP_FLAG);
    canvas.drawBitmap(src, null, new RectF(dx, dy, dx + drawW, dy + drawH), imgPaint);

    float base = dimMode == 0 ? 0.28f : (dimMode == 2 ? 0.58f : 0.43f);
    int topAlpha = Math.round(255f * (base * 0.58f));
    int midAlpha = Math.round(255f * (base * 0.84f));
    int botAlpha = Math.min(225, Math.round(255f * (base * 1.32f)));
    Paint scrim = new Paint(Paint.ANTI_ALIAS_FLAG);
    scrim.setShader(
        new LinearGradient(
            0, 0, 0, targetH,
            new int[] {
              Color.argb(topAlpha, 12, 10, 28),
              Color.argb(midAlpha, 14, 12, 30),
              Color.argb(botAlpha, 10, 8, 24)
            },
            new float[] {0f, 0.52f, 1f},
            Shader.TileMode.CLAMP));
    canvas.drawRect(0, 0, targetW, targetH, scrim);
    canvas.restore();

    Paint border = new Paint(Paint.ANTI_ALIAS_FLAG);
    border.setStyle(Paint.Style.STROKE);
    border.setStrokeWidth(2f);
    border.setColor(0x45ffffff);
    canvas.drawRoundRect(new RectF(1f, 1f, targetW - 1f, targetH - 1f), radius, radius, border);
    return out;
  }

  /** Renders a Binder-safe (<400 KB) rounded photo + framing + dark scrim for launcher widgets. */
  private static Bitmap renderBackgroundBitmap(Context c, int kind, boolean compact) {
    File file = resolveBgFile(c, kind);
    if (file == null) return null;
    Bitmap src = BitmapFactory.decodeFile(file.getPath());
    if (src == null) return null;
    try {
      float[] frame = resolveFrame(c, kind);
      return renderFramedBitmap(
          src, 440, compact ? 156 : 220, compact ? 28f : 34f, frame[0], frame[1], frame[2], getDimMode(c));
    } finally {
      src.recycle();
    }
  }

  // MARK: - Formatting & Time Helpers

  static String formatMoodLabel(String rawId, String fallback) {
    String id = rawId == null ? "" : rawId.trim().toLowerCase(Locale.US);
    String fb = fallback == null ? "" : fallback.trim();
    String lower = fb.toLowerCase(Locale.US);
    if (id.equals("miss-you") || lower.equals("miss you") || lower.equals("missing you")) return "Missing you";
    if (id.equals("kiss") || lower.equals("kiss") || lower.equals("sending a kiss")) return "Sending a kiss";
    if (id.equals("thinking") || lower.equals("thinking") || lower.equals("thinking of you")) return "Thinking of you";
    if (id.equals("proud") || lower.equals("proud") || lower.equals("proud of you")) return "Proud of you";
    if (id.equals("goodnight") || lower.equals("goodnight")) return "Goodnight";
    return fb;
  }

  static String number(long value) {
    return NumberFormat.getIntegerInstance(Locale.US).format(value);
  }

  static String time(String value) {
    if (value == null || value.isEmpty() || value.equals("null")) return "No hearts yet";
    long instant = Dates.instant(value);
    if (instant <= 0) return "No hearts yet";
    SimpleDateFormat f = new SimpleDateFormat("MMM d · h:mm a", Locale.US);
    f.setTimeZone(EASTERN_TZ);
    return f.format(new Date(instant)) + " ET";
  }

  private static String shortDateEt(long ms) {
    SimpleDateFormat f = new SimpleDateFormat("MMM d, yyyy", Locale.US);
    f.setTimeZone(EASTERN_TZ);
    return f.format(new Date(ms));
  }

  private static String monthDayEt(long ms) {
    SimpleDateFormat f = new SimpleDateFormat("MMM d", Locale.US);
    f.setTimeZone(EASTERN_TZ);
    return f.format(new Date(ms));
  }

  private static String breakdownText(long startMs, long nowMs) {
    if (startMs <= 0 || nowMs < startMs) return "0d";
    Calendar s = Calendar.getInstance(EASTERN_TZ, Locale.US);
    s.setTimeInMillis(startMs);
    Calendar n = Calendar.getInstance(EASTERN_TZ, Locale.US);
    n.setTimeInMillis(nowMs);
    int years = n.get(Calendar.YEAR) - s.get(Calendar.YEAR);
    int months = n.get(Calendar.MONTH) - s.get(Calendar.MONTH);
    int days = n.get(Calendar.DAY_OF_MONTH) - s.get(Calendar.DAY_OF_MONTH);
    if (days < 0) {
      Calendar prev = (Calendar) n.clone();
      prev.add(Calendar.MONTH, -1);
      days += prev.getActualMaximum(Calendar.DAY_OF_MONTH);
      months--;
    }
    if (months < 0) {
      months += 12;
      years--;
    }
    if (years < 0) { years = 0; months = 0; days = 0; }
    StringBuilder sb = new StringBuilder();
    if (years > 0) sb.append(years).append("y · ");
    if (months > 0 || years > 0) sb.append(months).append("m · ");
    sb.append(days).append("d");
    return sb.toString();
  }

  private static String[] nextRecurringInfo(long startMs, long nowMs, boolean yearly) {
    if (startMs <= 0) return new String[] {"—", "0"};
    Calendar base = Calendar.getInstance(EASTERN_TZ, Locale.US);
    base.setTimeInMillis(startMs);
    Calendar next = (Calendar) base.clone();
    int field = yearly ? Calendar.YEAR : Calendar.MONTH;
    int step = 1;
    next.add(field, step);
    while (next.getTimeInMillis() <= nowMs) {
      step++;
      next = (Calendar) base.clone();
      next.add(field, step);
    }
    long daysLeft = Math.max(0L, (long) Math.ceil((next.getTimeInMillis() - nowMs) / 86400000.0));
    return new String[] {monthDayEt(next.getTimeInMillis()), String.valueOf(daysLeft)};
  }

  private static String nextMilestoneSummary(long elapsedDays) {
    long[] marks = {50, 100, 150, 180, 200, 250, 300, 365, 500, 730, 1000, 1095, 1460, 1825};
    long next = ((elapsedDays / 365) + 1) * 365;
    for (long mk : marks) {
      if (mk > elapsedDays) { next = mk; break; }
    }
    long rem = Math.max(1L, next - elapsedDays);
    String lbl = next == 365 ? "1 yr" : (next % 365 == 0 ? (next / 365) + "y" : next + "d");
    return lbl + " in " + rem + "d";
  }

  private static String talkingInfo(String rawIso, long nowMs) {
    if (rawIso == null || rawIso.trim().isEmpty()) return "";
    try {
      Calendar c = Calendar.getInstance(EASTERN_TZ, Locale.US);
      String[] parts = rawIso.trim().split("-");
      c.clear();
      c.set(Integer.parseInt(parts[0]), Integer.parseInt(parts[1]) - 1, Integer.parseInt(parts[2]), 0, 0, 0);
      long ms = c.getTimeInMillis();
      long d = Math.max(0L, (nowMs - ms) / 86400000L);
      return "Talked " + monthDayEt(ms) + " (" + d + "d)";
    } catch (Exception ignored) {
      return "";
    }
  }

  private static String personDisplay(String raw) {
    if (raw == null) return "Love Jar";
    String s = raw.trim().toLowerCase(Locale.US);
    if (s.equals("asnat") || s.equals("asechka")) return "Asnat";
    if (s.equals("youssef") || s.equals("me")) return "Youssef";
    return raw.trim().isEmpty() ? "Love Jar" : raw.trim();
  }

  private static void render(Context c) throws Exception {
    build(c, new ApiClient(c), false);
  }

  static java.util.List<RemoteViews> previews(Context c, ApiClient api) throws Exception {
    return build(c, api, true);
  }

  private static java.util.List<RemoteViews> build(Context c, ApiClient api, boolean preview)
      throws Exception {
    java.util.List<RemoteViews> result = new java.util.ArrayList<>();
    AppWidgetManager manager = AppWidgetManager.getInstance(c);
    boolean installed = false;
    for (Class<?> type : TYPES)
      if (manager.getAppWidgetIds(new ComponentName(c, type)).length > 0) installed = true;
    if (!installed && !preview) return result;
    JSONObject data = api.canOpen() ? api.cached("/api/together", true) : null;
    JSONObject memories = api.canOpen() ? api.cached("/memories.json", true) : null;
    JSONObject keepsakes = api.canOpen() ? api.cached("/api/keepsakes", true) : null;
    JSONObject music = api.canOpen() ? api.cached("/api/music", true) : null;
    SharedPreferences prefs = c.getSharedPreferences("preferences", Context.MODE_PRIVATE);
    String actor = prefs.getString("person", "asnat");
    int bgRev = prefs.getInt("widget_bg_rev", 0);
    int dimMode = prefs.getInt("widget_bg_dim", 1);
    JSONObject days = data == null ? new JSONObject() : data.optJSONObject("heartDays");
    long asnat = 0, youssef = 0;
    if (days != null) {
      Iterator<String> keys = days.keys();
      while (keys.hasNext()) {
        JSONObject day = days.optJSONObject(keys.next());
        if (day != null) {
          asnat += day.optLong("asechka");
          youssef += day.optLong("me");
        }
      }
    }
    long nowMs = System.currentTimeMillis();
    String today = HeartCounts.day(nowMs);
    JSONObject daily = days == null ? null : days.optJSONObject(today),
        hearts = data == null ? null : data.optJSONObject("hearts");
    SharedHeartStreak streak = data == null ? null : SharedHeartStreak.calculate(data, today);
    JSONObject sinceObj = keepsakes == null ? null : keepsakes.optJSONObject("since");
    String since = sinceObj == null ? "" : sinceObj.optString("startedAt", "");
    String startedTalking = sinceObj == null ? "2026-09-27" : sinceObj.optString("startedTalkingAt", "2026-09-27");
    if (startedTalking.isEmpty()) startedTalking = "2026-09-27";
    long start = since.isEmpty() ? 0 : Dates.instant(since);
    long saved = data == null ? 0 : data.optLong("_savedAt");

    // Strictly read the OTHER person's mood and status note (never substitute signed-in user's own).
    String partnerKey = actor.equals("asnat") ? "me" : "asechka";
    String partnerName = actor.equals("asnat") ? "Youssef" : "Asnat";
    String partnerMoodChip = "", partnerMoodSymbol = "♡", partnerMoodLabel = "", partnerMoodTime = "";
    String partnerStatusLine = "";
    String pinnedNoteText = "", pinnedNoteAuthor = "", pinnedNoteAt = "";
    if (data != null) {
      JSONObject vibes = data.optJSONObject("heartVibes");
      if (vibes != null) {
        JSONObject pVibe = vibes.optJSONObject(partnerKey);
        if (pVibe != null && !pVibe.optString("vibe").isEmpty()) {
          long ms = Dates.instant(pVibe.optString("sentAt"));
          if (ms <= 0 || nowMs - ms <= 24L * 3600L * 1000L) {
            String rawId = pVibe.optString("vibe");
            String[] meta = HomeExtras.vibeMeta(rawId);
            partnerMoodSymbol = pVibe.optString("symbol", meta[0]);
            partnerMoodLabel = formatMoodLabel(rawId, pVibe.optString("label", meta[1]));
            partnerMoodTime = time(pVibe.optString("sentAt"));
            if (partnerMoodTime.equals("No hearts yet")) partnerMoodTime = "";
            partnerMoodChip = partnerMoodSymbol + " " + partnerName + " · " + partnerMoodLabel;
          }
        }
      }
      JSONObject notes = data.optJSONObject("statusNotes");
      if (notes != null) {
        JSONObject pNote = notes.optJSONObject(partnerKey);
        if (pNote != null) {
          String txt = pNote.optString("text", "").trim();
          long ms = Dates.instant(pNote.optString("sentAt"));
          if (!txt.isEmpty() && (ms <= 0 || nowMs - ms <= 24L * 3600L * 1000L)) {
            partnerStatusLine = "💬 " + partnerName + ": “" + txt + "”";
          }
        }
      }
      JSONObject pinned = data.optJSONObject("pinnedNote");
      if (pinned != null) {
        pinnedNoteText = pinned.optString("text", pinned.optString("preview", "")).trim();
        pinnedNoteAuthor = personDisplay(pinned.optString("from", ""));
        pinnedNoteAt = pinned.optString("createdAt", "");
      }
    }
    JSONObject momentSong = music == null ? null : music.optJSONObject("moment");
    String songTitle = momentSong == null ? "" : momentSong.optString("title", "").trim();
    String songArtist = momentSong == null ? "" : momentSong.optString("artist", "").trim();
    String songNote = momentSong == null ? "" : momentSong.optString("note", "").trim();
    String songActor = momentSong == null ? "" : momentSong.optString("actor", "").trim();

    String generalStatus = !partnerStatusLine.isEmpty() ? partnerStatusLine : partnerMoodChip;

    StringBuilder identity = new StringBuilder();
    for (Class<?> type : TYPES)
      identity.append(
          java.util.Arrays.toString(manager.getAppWidgetIds(new ComponentName(c, type))));
    String fingerprint =
        actor
            + today
            + days
            + hearts
            + since
            + startedTalking
            + partnerMoodChip
            + partnerStatusLine
            + pinnedNoteText
            + songTitle
            + songNote
            + bgRev
            + "-"
            + dimMode
            + (memories == null ? "" : memories.optJSONArray("quotes"))
            + nowMs / 21600000L
            + identity.toString();
    if (!preview && previous.equals(fingerprint)) return result;
    if (!preview) previous = fingerprint;

    for (int kind = 0; kind < TYPES.length; kind++)
      for (int id :
          preview ? new int[] {kind} : manager.getAppWidgetIds(new ComponentName(c, TYPES[kind]))) {
        boolean compact =
            !preview
                && manager
                        .getAppWidgetOptions(id)
                        .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 164)
                    < 130;
        RemoteViews v =
            new RemoteViews(
                c.getPackageName(),
                compact ? R.layout.universe_widget_compact : R.layout.universe_widget);

        Bitmap bgBitmap = renderBackgroundBitmap(c, kind, compact);
        boolean hasPhoto = bgBitmap != null;
        if (hasPhoto) {
          v.setImageViewBitmap(R.id.widget_bg_image, bgBitmap);
          v.setViewVisibility(R.id.widget_bg_image, View.VISIBLE);
          v.setInt(R.id.widget_surface, "setBackgroundResource", android.R.color.transparent);
        } else {
          v.setViewVisibility(R.id.widget_bg_image, View.GONE);
          v.setInt(R.id.widget_surface, "setBackgroundResource", SURFACE_DRAWABLES[kind]);
        }

        int accentColor = hasPhoto ? 0xffEAE0FF : LIGHT_ACCENTS[kind];
        int titleColor = hasPhoto ? Color.WHITE : LIGHT_ACCENTS[kind];
        int primaryColor = hasPhoto ? Color.WHITE : 0xff202a48;
        int secondaryColor = hasPhoto ? 0xd8ffffff : 0xff586280;
        int footerColor = hasPhoto ? 0xb8ffffff : 0xff7b8399;
        int tileDrawable = hasPhoto ? R.drawable.widget_tile_dark : R.drawable.widget_tile_light;
        int pillDrawable = hasPhoto ? R.drawable.widget_pill_dark : R.drawable.widget_pill_light;
        int iconDrawable = hasPhoto ? R.drawable.widget_icon_dark : R.drawable.widget_icon_light;

        v.setInt(R.id.widget_left, "setBackgroundResource", tileDrawable);
        v.setInt(R.id.widget_right, "setBackgroundResource", tileDrawable);
        v.setInt(R.id.widget_icon, "setBackgroundResource", iconDrawable);
        v.setInt(R.id.widget_badge, "setBackgroundResource", pillDrawable);
        v.setInt(R.id.widget_time_strip, "setBackgroundResource", pillDrawable);
        if (!compact) v.setInt(R.id.widget_status, "setBackgroundResource", pillDrawable);

        v.setTextColor(R.id.widget_icon, accentColor);
        v.setTextColor(R.id.widget_title, titleColor);
        v.setTextColor(R.id.widget_badge, titleColor);
        v.setTextColor(R.id.widget_left_label, accentColor);
        v.setTextColor(R.id.widget_right_label, accentColor);
        v.setTextColor(R.id.widget_main, primaryColor);
        v.setTextColor(R.id.widget_secondary, primaryColor);
        v.setTextColor(R.id.widget_timer, primaryColor);
        v.setTextColor(R.id.widget_detail, secondaryColor);
        v.setTextColor(R.id.widget_extra, secondaryColor);
        v.setTextColor(R.id.widget_time_strip, primaryColor);
        v.setTextColor(R.id.widget_status, titleColor);
        v.setTextColor(R.id.widget_updated, footerColor);

        v.setTextViewText(R.id.widget_title, TITLES[kind]);
        v.setTextViewText(R.id.widget_icon, ICONS[kind]);
        v.setViewVisibility(R.id.widget_timer, View.GONE);
        v.setViewVisibility(R.id.widget_secondary, View.VISIBLE);
        v.setViewVisibility(R.id.widget_time_strip, View.GONE);
        boolean singleCard = data == null || kind == 0 || kind == 7 || kind == 8;
        v.setViewVisibility(R.id.widget_right, singleCard ? View.GONE : View.VISIBLE);
        v.setViewVisibility(R.id.widget_divider, singleCard ? View.GONE : View.VISIBLE);
        v.setViewVisibility(R.id.widget_left_label, data == null || kind == 0 ? View.GONE : View.VISIBLE);

        String badgeText = SUBTITLES[kind];
        String timeStripText = "";
        String footerStatus = generalStatus;
        String primary = "Open Asechka ♡",
            detail = "Connect once to fill our little widget",
            extra = "",
            secondary = "",
            leftLabel = "",
            rightLabel = "";

        if (data != null) {
          if (kind == 0) {
            JSONArray quotes = memories == null ? null : memories.optJSONArray("quotes");
            if (quotes != null && quotes.length() > 0) {
              int index = (int) ((nowMs / 21600000L) % quotes.length());
              Object raw = quotes.opt(index);
              primary =
                  "“"
                      + (raw instanceof JSONObject
                          ? ((JSONObject) raw).optString("text")
                          : String.valueOf(raw))
                      + "”";
            } else primary = "A little life, a lot of love.";
            detail = "";
          }
          if (kind == 1) {
            boolean a = actor.equals("asnat");
            primary = number(a ? asnat : youssef) + " ♡";
            leftLabel = SocialFeed.nameOf(actor).toUpperCase(Locale.US);
            detail = "all hearts sent";
            JSONObject last = hearts == null ? null : hearts.optJSONObject(a ? "asechka" : "me");
            rightLabel = "LAST SENT";
            secondary = time(last == null ? "" : last.optString("sentAt"));
            extra = "a little love, kept close";
          }
          if (kind == 2) {
            leftLabel = "ASNAT";
            rightLabel = "YOUSSEF";
            primary = number(asnat) + " ♡";
            secondary = number(youssef) + " ♡";
            JSONObject a = hearts == null ? null : hearts.optJSONObject("asechka"),
                y = hearts == null ? null : hearts.optJSONObject("me");
            detail = time(a == null ? "" : a.optString("sentAt"));
            extra = time(y == null ? "" : y.optString("sentAt"));
          }
          if (kind == 3) {
            leftLabel = "ASNAT";
            rightLabel = "YOUSSEF";
            primary = number(daily == null ? 0 : daily.optLong("asechka")) + " ♡";
            secondary = number(daily == null ? 0 : daily.optLong("me")) + " ♡";
            detail = "hearts today";
            extra = "hearts today · ET";
          }
          if (kind == 4) {
            long elapsedDays = start > 0 ? Math.max(0L, (nowMs - start) / 86400000L) : 0L;
            String bd = breakdownText(start, nowMs);
            String[] nextMo = nextRecurringInfo(start, nowMs, false);
            String[] nextYr = nextRecurringInfo(start, nowMs, true);
            String milestone = nextMilestoneSummary(elapsedDays);
            String talked = talkingInfo(startedTalking, nowMs);
            leftLabel = start > 0 ? "TOGETHER · " + bd.toUpperCase(Locale.US) : "TOGETHER";
            rightLabel = "LIVE CLOCK · ET";
            primary = start > 0 ? number(elapsedDays) + "d" : "—";
            secondary = "Set our beginning";
            detail = start > 0 ? "Since " + shortDateEt(start) : "Open Since us";
            if (start > 0) {
              v.setViewVisibility(R.id.widget_timer, View.VISIBLE);
              v.setViewVisibility(R.id.widget_secondary, View.GONE);
              v.setChronometer(
                  R.id.widget_timer,
                  SystemClock.elapsedRealtime() - (nowMs - start),
                  "%s",
                  true);
              extra = compact
                  ? "Next mo " + nextMo[0] + " (" + nextMo[1] + "d)"
                  : "Milestone " + milestone;
              StringBuilder strip = new StringBuilder();
              strip.append("Next mo ").append(nextMo[0]).append(" (").append(nextMo[1]).append("d)");
              strip.append(" · Anniv ").append(nextYr[0]).append(" (").append(nextYr[1]).append("d)");
              if (!talked.isEmpty()) strip.append(" · ").append(talked);
              timeStripText = strip.toString();
            } else {
              extra = "hours · minutes · seconds";
            }
            // Strictly show partner's selected mood (never own mood)
            badgeText = !partnerMoodChip.isEmpty() ? partnerMoodChip : (start > 0 ? bd : "Time & mood");
            if (!partnerStatusLine.isEmpty()) {
              footerStatus = partnerStatusLine;
            } else if (partnerMoodChip.isEmpty()) {
              footerStatus = "♡ Waiting for " + partnerName + "’s mood";
            } else {
              footerStatus = "";
            }
          }
          if (kind == 5) {
            leftLabel = "OUR STREAK";
            rightLabel = "SAVED LIVES";
            primary = number(streak.days);
            secondary = number(streak.lives) + " ✦";
            detail = "days together";
            extra = streak.todayComplete ? "Today is covered ♡" : "Send a heart to cover today";
          }
          if (kind == 6) {
            // Dedicated Partner's Mood Spotlight (strictly other person)
            leftLabel = partnerName.toUpperCase(Locale.US) + "’S MOOD";
            rightLabel = "STATUS NOTE";
            if (!partnerMoodLabel.isEmpty()) {
              primary = partnerMoodSymbol + " " + partnerMoodLabel;
              detail = !partnerMoodTime.isEmpty() ? "Sent · " + partnerMoodTime : "Live from " + partnerName;
            } else {
              primary = "♡ Quiet right now";
              detail = "Waiting for " + partnerName + "’s mood";
            }
            if (!partnerStatusLine.isEmpty()) {
              secondary = partnerStatusLine.replaceFirst("^💬 [^:]+: ", "");
              extra = "From " + partnerName;
            } else {
              secondary = "No note yet";
              extra = "Only " + partnerName + "’s live status";
            }
            badgeText = partnerName;
            footerStatus = "";
          }
          if (kind == 7) {
            // Pinned Love Jar Note
            if (!pinnedNoteText.isEmpty()) {
              leftLabel = "FROM " + pinnedNoteAuthor.toUpperCase(Locale.US);
              primary = "“" + pinnedNoteText + "”";
              detail = !pinnedNoteAt.isEmpty() ? "Pinned · " + time(pinnedNoteAt) : "Pinned Love Jar note ♡";
              badgeText = "From " + pinnedNoteAuthor + " ♡";
            } else {
              leftLabel = "LOVE JAR";
              primary = "No pinned note yet";
              detail = "Pin a Love Jar note in Asechka to keep it here ♡";
              badgeText = "Love Jar";
            }
          }
          if (kind == 8) {
            // Song of the Moment
            if (!songTitle.isEmpty()) {
              String pickedBy = songActor.isEmpty() ? "On repeat" : "Picked by " + personDisplay(songActor);
              leftLabel = pickedBy.toUpperCase(Locale.US);
              primary = "♪ " + songTitle;
              detail = songArtist + (!songNote.isEmpty() ? " · “" + songNote + "”" : "");
              badgeText = pickedBy;
            } else {
              leftLabel = "SONG OF THE MOMENT";
              primary = "Pick a song on repeat";
              detail = "Choose our track in Music to show it here ♡";
              badgeText = "On repeat";
            }
          }
          if (kind == 9) {
            // Dedicated Next Milestone Countdown
            long elapsedDays = start > 0 ? Math.max(0L, (nowMs - start) / 86400000L) : 0L;
            String[] nextMo = nextRecurringInfo(start, nowMs, false);
            String[] nextYr = nextRecurringInfo(start, nowMs, true);
            String milestone = nextMilestoneSummary(elapsedDays);
            String talked = talkingInfo(startedTalking, nowMs);
            leftLabel = "NEXT MONTH";
            rightLabel = "ANNIVERSARY";
            primary = nextMo[0];
            detail = "0".equals(nextMo[1]) ? "Today ♡" : "in " + nextMo[1] + " days";
            secondary = nextYr[0];
            extra = "0".equals(nextYr[1]) ? "Today ♡" : "in " + nextYr[1] + " days";
            badgeText = "Next " + milestone;
            timeStripText = "Milestone: " + milestone + (!talked.isEmpty() ? " · " + talked : "");
          }
        }

        v.setViewVisibility(R.id.widget_badge, badgeText.isEmpty() ? View.GONE : View.VISIBLE);
        v.setTextViewText(R.id.widget_badge, badgeText);
        v.setViewVisibility(
            R.id.widget_time_strip, !compact && !timeStripText.isEmpty() ? View.VISIBLE : View.GONE);
        v.setTextViewText(R.id.widget_time_strip, timeStripText);

        v.setTextViewText(R.id.widget_main, primary);
        v.setTextViewText(R.id.widget_secondary, secondary);
        v.setTextViewText(R.id.widget_left_label, leftLabel);
        v.setTextViewText(R.id.widget_right_label, rightLabel);
        boolean textHeavyMain = kind == 0 || kind == 6 || kind == 7 || kind == 8 || data == null;
        v.setTextViewTextSize(
            R.id.widget_main,
            android.util.TypedValue.COMPLEX_UNIT_SP,
            compact
                ? (textHeavyMain ? 14 : 18)
                : (textHeavyMain ? 15.5f : primary.length() > 9 ? 19 : 24));
        v.setTextViewTextSize(
            R.id.widget_secondary,
            android.util.TypedValue.COMPLEX_UNIT_SP,
            compact ? 16 : (kind == 1 || kind == 6 ? 13.5f : secondary.length() > 9 ? 19 : 24));
        v.setInt(
            R.id.widget_main,
            "setMaxLines",
            kind == 0 || kind == 7 ? (compact ? 2 : 3) : (kind == 6 || kind == 8 || data == null ? 2 : 1));
        v.setInt(R.id.widget_secondary, "setMaxLines", kind == 1 || kind == 6 ? 2 : 1);
        v.setViewVisibility(R.id.widget_detail, detail.isEmpty() ? View.GONE : View.VISIBLE);
        v.setTextViewText(R.id.widget_detail, detail);
        v.setTextViewText(R.id.widget_extra, extra);
        v.setViewVisibility(R.id.widget_status, footerStatus.isEmpty() ? View.GONE : View.VISIBLE);
        v.setTextViewText(R.id.widget_status, footerStatus);
        v.setTextViewText(
            R.id.widget_updated,
            saved > 0 ? "Saved · " + time(Dates.timestamp(saved)) : "asechka. · tap to open");
        Intent intent =
            new Intent(c, MainActivity.class)
                .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        v.setOnClickPendingIntent(
            R.id.widget_surface,
            PendingIntent.getActivity(
                c,
                100 + kind,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT | PendingIntent.FLAG_IMMUTABLE));
        if (preview) result.add(v);
        else manager.updateAppWidget(id, v);
      }
    return result;
  }
}
