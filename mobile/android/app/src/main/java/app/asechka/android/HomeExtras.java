package app.asechka.android;

import android.animation.*;
import android.app.*;
import android.graphics.*;
import android.os.*;
import android.view.*;
import android.widget.*;
import java.util.*;
import org.json.*;

/** Home hub: hearts + vibes + milestones, camera/vault, 4 shortcuts, location, daily prompt, Love Jar, song of the moment, and On This Day. */
final class HomeExtras {
  interface Open {
    void open(int destination);
  }

  static final String[][] VIBES = {
    {"miss-you", "🥺", "Miss you"},
    {"goodnight", "🌙", "Goodnight"},
    {"thinking", "💭", "Thinking"},
    {"proud", "✨", "Proud"},
    {"kiss", "💋", "Kiss"}
  };

  static String[] vibeMeta(String id) {
    if (id != null) {
      for (String[] v : VIBES) if (v[0].equals(id)) return new String[] {v[1], v[2]};
    }
    return new String[] {"♡", "Thinking of you"};
  }

  final Activity activity;
  final ApiClient api;
  final Ui u;
  final Open open;
  final Handler main = new Handler(Looper.getMainLooper());
  static volatile boolean scrolling;
  private static java.lang.ref.WeakReference<ObjectAnimator> activePulse = new java.lang.ref.WeakReference<>(null);

  static void setScrolling(boolean isScrolling) {
    scrolling = isScrolling;
    ObjectAnimator pulse = activePulse.get();
    if (pulse == null) return;
    if (isScrolling && pulse.isRunning() && !pulse.isPaused()) pulse.pause();
    else if (!isScrolling && pulse.isPaused()) pulse.resume();
  }
  private long cachedStartMs;
  TextView counts, streak, milestoneText, partnerVibeText, myVibeText, partnerStatusText, myStatusText, streakShieldText, streakShieldBtn, elapsed, sinceLabel, cameraSub, vaultSub, milestoneNextText;
  LinearLayout streakShieldBar;
  String lastSeenNudgeId = "";
  final Map<String, TextView> vibeChips = new LinkedHashMap<>();
  String selectedVibeId = "", pendingVibeId = "";
  MilestoneRingView milestoneRing;
  ObjectAnimator heartPulse;
  private TextView sendState;
  LinearLayout digestSlot, promptSlot, recapSlot, loveJarSlot, momentSlot, throwbackSlot;

  private static final class MilestoneRingView extends View {
    private final Paint trackPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint arcPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint textPaint = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF oval = new RectF();
    private final float stroke;
    private float progress = 0.08f;
    private String label = "50d";

    MilestoneRingView(android.content.Context c) {
      super(c);
      float d = c.getResources().getDisplayMetrics().density;
      stroke = 4.2f * d;
      trackPaint.setStyle(Paint.Style.STROKE);
      trackPaint.setStrokeWidth(stroke);
      trackPaint.setColor(0x286b5cb5);
      arcPaint.setStyle(Paint.Style.STROKE);
      arcPaint.setStrokeWidth(stroke);
      arcPaint.setStrokeCap(Paint.Cap.ROUND);
      arcPaint.setColor(0xff6c5ce7);
      textPaint.setColor(Ui.INK);
      textPaint.setTextAlign(Paint.Align.CENTER);
      textPaint.setTextSize(10f * d);
      textPaint.setFakeBoldText(true);
    }

    void setState(float p, String lbl) {
      float clamped = Math.max(0.08f, Math.min(1f, p));
      String next = lbl == null ? "" : lbl;
      if (Math.abs(clamped - progress) < 0.005f && next.equals(label)) return;
      progress = clamped;
      label = next;
      invalidate();
    }

    @Override
    protected void onDraw(Canvas canvas) {
      float pad = stroke / 2f + 1f;
      oval.set(pad, pad, getWidth() - pad, getHeight() - pad);
      canvas.drawOval(oval, trackPaint);
      canvas.drawArc(oval, -90f, 360f * progress, false, arcPaint);
      Paint.FontMetrics fm = textPaint.getFontMetrics();
      float cy = getHeight() / 2f - (fm.ascent + fm.descent) / 2f;
      canvas.drawText(label, getWidth() / 2f, cy, textPaint);
    }
  }
  LiveLocationCard locationCard;
  LinearLayout root;
  HeartRain rain;
  JSONObject bundledKeepsakes;
  final Runnable flush;
  final java.util.concurrent.ExecutorService heartWriter =
      java.util.concurrent.Executors.newSingleThreadExecutor();
  int pendingWrites, shownStreak;
  private long tapSerial;
  private boolean updating;
  private String lastDigestSignature, lastRecapSignature, lastPromptSignature, lastJarSignature, lastMomentSignature, lastThrowbackSignature;
  private boolean recapExpanded;
  private EditText replyDraft;
  private String draftDay = "", draftActor = "";
  private boolean promptSubmitting, savingQuote;
  private final java.util.concurrent.ConcurrentLinkedQueue<String[]> taps =
      new java.util.concurrent.ConcurrentLinkedQueue<>();
  private final java.util.concurrent.atomic.AtomicBoolean writing =
      new java.util.concurrent.atomic.AtomicBoolean();
  private static final TimeZone EASTERN_TZ = TimeZone.getTimeZone("America/New_York");
  long shownOwn, shownOther, shownTotalAllTime;
  String shownDay;
  boolean closed, shownTodayComplete;
  int shownLives;
  private int cachedEtHour = -1;
  private long cachedEtHourAt;
  private int lastShieldMode = -1;
  final Runnable drainRunnable = this::drainTaps;
  final Runnable settle =
      () -> {
        if (!closed && pendingWrites == 0) update();
      };

  HomeExtras(Activity a, ApiClient api, Open open, Runnable flush) {
    activity = a;
    this.api = api;
    u = new Ui(a);
    this.open = open;
    this.flush = flush;
  }

  String from() {
    return activity
            .getSharedPreferences("preferences", 0)
            .getString("person", "asnat")
            .equals("asnat")
        ? "asechka"
        : "me";
  }

  String partnerKey() {
    return from().equals("me") ? "asechka" : "me";
  }

  String partner() {
    return from().equals("me") ? "Asnat" : "Youssef";
  }

  private static void setIfChanged(TextView tv, String value) {
    if (tv == null) return;
    String next = value == null ? "" : value;
    CharSequence cur = tv.getText();
    if (cur == null || !next.equals(cur.toString())) tv.setText(next);
  }

  private void tickClock() {
    if (elapsed == null || cachedStartMs <= 0 || scrolling) return;
    long seconds = Math.max(0, (System.currentTimeMillis() - cachedStartMs) / 1000);
    long days = seconds / 86400;
    setIfChanged(
        elapsed,
        String.format(
            Locale.US,
            "%d days · %02d:%02d:%02d",
            days,
            seconds / 3600 % 24,
            seconds / 60 % 60,
            seconds % 60));
  }

  final Runnable tick =
      new Runnable() {
        public void run() {
          if (root != null && root.isAttachedToWindow()) {
            tickClock();
            main.postDelayed(this, 1000);
          }
        }
      };

  LinearLayout view() {
    rain = ((MainActivity) activity).hearts();
    root = u.column();
    root.setPadding(u.dp(16), 0, u.dp(16), 0);
    root.addOnAttachStateChangeListener(
        new View.OnAttachStateChangeListener() {
          public void onViewAttachedToWindow(View v) {
            main.removeCallbacks(tick);
            update();
            main.postDelayed(tick, 1000);
          }

          public void onViewDetachedFromWindow(View v) {
            main.removeCallbacks(tick);
            if (heartPulse != null) heartPulse.cancel();
          }
        });
    // 0. Warm time-of-day greeting row
    LinearLayout greetRow = u.row(8);
    greetRow.setGravity(Gravity.CENTER_VERTICAL);
    greetRow.setPadding(u.dp(4), 0, u.dp(4), u.dp(8));
    int hour = Calendar.getInstance().get(Calendar.HOUR_OF_DAY);
    String salute = hour < 5 ? "Late night thoughts," : hour < 12 ? "Good morning," : hour < 17 ? "Good afternoon," : hour < 22 ? "Good evening," : "Sweet night,";
    String myName = from().equals("asechka") ? "Asnat" : "Youssef";
    TextView greetText = u.text(salute + " " + myName + " ♡", 13, Ui.INK);
    Compat.font(greetText, R.font.dm_sans, 600);
    greetRow.addView(greetText, new LinearLayout.LayoutParams(0, -2, 1));
    TextView dateStamp = u.text(new java.text.SimpleDateFormat("EEE, MMM d", Locale.getDefault()).format(new Date()), 11, Ui.MUTED);
    Compat.font(dateStamp, R.font.dm_sans, 500);
    greetRow.addView(dateStamp);
    root.addView(greetRow);
    digestSlot = u.column();
    digestSlot.setVisibility(View.GONE);
    u.add(root, digestSlot, 4);
    // 1. Centered Heart Card + Hero Send Button + Vibes + Partner Vibe + Milestone
    LinearLayout heart = u.card(root, Ui.PALE);
    ((LinearLayout.LayoutParams) heart.getLayoutParams()).topMargin = 0;
    heart.setGravity(Gravity.CENTER_HORIZONTAL);
    heart.setBackground(u.shape(Ui.PALE, 22, 0x1a6b5cb5));
    heart.setPadding(u.dp(14), u.dp(11), u.dp(14), u.dp(11));
    LinearLayout summary = u.column();
    summary.setMinimumHeight(u.dp(32));
    summary.setGravity(Gravity.CENTER_HORIZONTAL);
    LinearLayout statsLine = u.row(8);
    statsLine.setGravity(Gravity.CENTER);
    counts = u.text("", 13, Ui.INK);
    Compat.font(counts, R.font.dm_sans, 500);
    statsLine.addView(counts);
    TextView dotSep = u.text("·", 12, Ui.MUTED);
    statsLine.addView(dotSep);
    streak = u.text("", 12, Ui.PURPLE);
    Compat.font(streak, R.font.dm_sans, 600);
    statsLine.addView(streak);
    summary.addView(statsLine);
    milestoneText = u.text("", 11, Ui.MUTED);
    milestoneText.setGravity(Gravity.CENTER);
    milestoneText.setVisibility(View.GONE);
    u.add(summary, milestoneText, 3);
    summary.setContentDescription("Our heart history");
    summary.setOnClickListener(v -> history());
    summary.setOnLongClickListener(
        v -> {
          history();
          return true;
        });
    heart.addView(summary, new LinearLayout.LayoutParams(-1, -2));

    Button send = u.button("Send a heart", false, null);
    send.setTextSize(15);
    send.setTextColor(Ui.INK);
    send.setGravity(Gravity.CENTER);
    send.setSingleLine(true);
    send.setPadding(u.dp(20), 0, u.dp(20), 0);
    android.graphics.drawable.Drawable heartIcon = activity.getDrawable(R.drawable.ic_send_heart);
    heartIcon.setBounds(0, 0, u.dp(18), u.dp(18));
    send.setCompoundDrawablesRelative(heartIcon, null, null, null);
    send.setCompoundDrawablePadding(u.dp(9));
    android.graphics.drawable.GradientDrawable sendSurface = u.shape(Color.WHITE, 100);
    sendSurface.setStroke(u.dp(1), 0x2e6b5cb5);
    send.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x1f6c5ce7), sendSurface, null));
    send.setElevation(0);
    send.setContentDescription("Send a heart to " + partner());
    send.setOnClickListener(v -> send(v, ""));
    LinearLayout.LayoutParams sendParams = new LinearLayout.LayoutParams(-1, u.dp(46));
    sendParams.setMargins(u.dp(4), u.dp(8), u.dp(4), 0);
    heart.addView(send, sendParams);
    sendState = u.text("", 12, Ui.PURPLE);
    sendState.setVisibility(View.GONE);
    sendState.setAccessibilityLiveRegion(View.ACCESSIBILITY_LIVE_REGION_POLITE);
    sendState.setGravity(Gravity.CENTER);
    u.add(heart, sendState, 4);
    if (Motion.enabled(activity)) {
      heartPulse = ObjectAnimator.ofPropertyValuesHolder(
          send,
          PropertyValuesHolder.ofFloat(View.SCALE_X, 1f, 1.02f),
          PropertyValuesHolder.ofFloat(View.SCALE_Y, 1f, 1.02f));
      heartPulse.setDuration(1100);
      heartPulse.setInterpolator(Motion.EASE);
      heartPulse.setRepeatMode(ValueAnimator.REVERSE);
      heartPulse.setRepeatCount(ValueAnimator.INFINITE);
      activePulse = new java.lang.ref.WeakReference<>(heartPulse);
      send.addOnAttachStateChangeListener(
          new View.OnAttachStateChangeListener() {
            public void onViewAttachedToWindow(View v) {
              if (heartPulse != null && !closed && Motion.enabled(activity) && !scrolling) {
                if (heartPulse.isPaused()) heartPulse.resume();
                else if (!heartPulse.isRunning()) heartPulse.start();
              }
            }

            public void onViewDetachedFromWindow(View v) {
              if (heartPulse != null && heartPulse.isRunning()) heartPulse.pause();
            }
          });
    }

    partnerVibeText = u.text("", 11, Ui.PURPLE);
    Compat.font(partnerVibeText, R.font.dm_sans, 600);
    partnerVibeText.setGravity(Gravity.CENTER);
    partnerVibeText.setPadding(u.dp(10), u.dp(4), u.dp(10), u.dp(4));
    partnerVibeText.setBackground(u.shape(0xb8ffffff, 100));
    partnerVibeText.setVisibility(View.GONE);
    LinearLayout.LayoutParams vibePillParams = new LinearLayout.LayoutParams(-2, -2);
    vibePillParams.topMargin = u.dp(8);
    heart.addView(partnerVibeText, vibePillParams);

    myVibeText = u.text("", 11, Color.WHITE);
    Compat.font(myVibeText, R.font.dm_sans, 600);
    myVibeText.setGravity(Gravity.CENTER);
    myVibeText.setPadding(u.dp(10), u.dp(4), u.dp(10), u.dp(4));
    myVibeText.setBackground(u.shape(Ui.PURPLE, 100));
    myVibeText.setVisibility(View.GONE);
    LinearLayout.LayoutParams myVibePillParams = new LinearLayout.LayoutParams(-2, -2);
    myVibePillParams.topMargin = u.dp(6);
    heart.addView(myVibeText, myVibePillParams);

    partnerStatusText = u.text("", 11, Ui.INK);
    Compat.font(partnerStatusText, R.font.dm_sans, 500);
    partnerStatusText.setGravity(Gravity.CENTER);
    partnerStatusText.setPadding(u.dp(10), u.dp(4), u.dp(10), u.dp(4));
    partnerStatusText.setBackground(u.shape(0xd8ffffff, 100, 0x226b5cb5));
    partnerStatusText.setVisibility(View.GONE);
    LinearLayout.LayoutParams pStatusParams = new LinearLayout.LayoutParams(-2, -2);
    pStatusParams.topMargin = u.dp(6);
    heart.addView(partnerStatusText, pStatusParams);

    myStatusText = u.text("", 11, Ui.PURPLE);
    Compat.font(myStatusText, R.font.dm_sans, 500);
    myStatusText.setGravity(Gravity.CENTER);
    myStatusText.setPadding(u.dp(10), u.dp(4), u.dp(10), u.dp(4));
    myStatusText.setBackground(u.shape(0xd8ffffff, 100, 0x226b5cb5));
    myStatusText.setVisibility(View.GONE);
    myStatusText.setOnClickListener(v -> openStatusNoteDialog());
    LinearLayout.LayoutParams mStatusParams = new LinearLayout.LayoutParams(-2, -2);
    mStatusParams.topMargin = u.dp(4);
    heart.addView(myStatusText, mStatusParams);

    streakShieldBar = u.row(8);
    streakShieldBar.setGravity(Gravity.CENTER_VERTICAL);
    streakShieldBar.setPadding(u.dp(10), u.dp(7), u.dp(10), u.dp(7));
    streakShieldBar.setBackground(u.shape(0xfffff8ed, 14, 0xffedd9c0));
    streakShieldBar.setVisibility(View.GONE);
    streakShieldText = u.text("", 11, 0xff5c4328);
    Compat.font(streakShieldText, R.font.dm_sans, 600);
    streakShieldBar.addView(streakShieldText, new LinearLayout.LayoutParams(0, -2, 1));
    streakShieldBtn = u.text("Send ♡", 11, Color.WHITE);
    Compat.font(streakShieldBtn, R.font.dm_sans, 700);
    streakShieldBtn.setPadding(u.dp(10), u.dp(5), u.dp(10), u.dp(5));
    streakShieldBtn.setBackground(u.shape(Ui.PURPLE, 100));
    streakShieldBar.addView(streakShieldBtn, new LinearLayout.LayoutParams(-2, -2));
    LinearLayout.LayoutParams shieldParams = new LinearLayout.LayoutParams(-1, -2);
    shieldParams.topMargin = u.dp(8);
    heart.addView(streakShieldBar, shieldParams);

    // Vibes stay in a single scrollable row after today’s question.
    HorizontalScrollView vibeScroll = new HorizontalScrollView(activity);
    vibeScroll.setHorizontalScrollBarEnabled(false);
    vibeScroll.setClipToPadding(false);
    vibeScroll.setClipChildren(false);
    LinearLayout vibeRow = u.row(6);
    vibeRow.setPadding(u.dp(2), u.dp(2), u.dp(2), u.dp(2));
    vibeChips.clear();
    for (String[] vibe : VIBES) {
      final String vibeId = vibe[0], vibeSymbol = vibe[1], vibeLabel = vibe[2];
      TextView chip = u.text(vibeSymbol + " " + vibeLabel, 11, Ui.INK);
      chip.setPadding(u.dp(10), u.dp(6), u.dp(10), u.dp(6));
      chip.setOnClickListener(
          v -> {
            pendingVibeId = vibeId;
            selectedVibeId = vibeId;
            renderVibeChips();
            renderOwnVibe(vibeId, vibeSymbol, vibeLabel);
            send(v, vibeId);
          });
      vibeChips.put(vibeId, chip);
      vibeRow.addView(chip);
    }
    TextView burstChip = u.text("+10 ♡", 11, Ui.PURPLE);
    Compat.font(burstChip, R.font.dm_sans, 600);
    burstChip.setPadding(u.dp(10), u.dp(6), u.dp(10), u.dp(6));
    android.graphics.drawable.GradientDrawable burstBg = u.shape(Ui.PALE, 100);
    burstBg.setStroke(u.dp(1), 0x386b5cb5);
    burstChip.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x1f6c5ce7), burstBg, null));
    burstChip.setContentDescription("Send a burst of 10 hearts");
    burstChip.setOnClickListener(
        v -> {
          send(v, "", 10);
        });
    vibeRow.addView(burstChip);

    TextView nudgeChip = u.text("💫 Nudge", 11, 0xff9c3b72);
    Compat.font(nudgeChip, R.font.dm_sans, 600);
    nudgeChip.setPadding(u.dp(10), u.dp(6), u.dp(10), u.dp(6));
    android.graphics.drawable.GradientDrawable nudgeBg = u.shape(0xfffff4fa, 100, 0xfff0cde2);
    nudgeChip.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x229c3b72), nudgeBg, null));
    nudgeChip.setContentDescription("Send a thinking-of-you nudge");
    nudgeChip.setOnClickListener(v -> sendNudge(v, ""));
    vibeRow.addView(nudgeChip);

    TextView statusChip = u.text("💬 Status", 11, Ui.INK);
    Compat.font(statusChip, R.font.dm_sans, 600);
    statusChip.setPadding(u.dp(10), u.dp(6), u.dp(10), u.dp(6));
    android.graphics.drawable.GradientDrawable statusBg = u.shape(Ui.BLUE, 100, 0x336b5cb5);
    statusChip.setBackground(
        new android.graphics.drawable.RippleDrawable(
            android.content.res.ColorStateList.valueOf(0x1f6c5ce7), statusBg, null));
    statusChip.setContentDescription("Set your custom status note");
    statusChip.setOnClickListener(v -> openStatusNoteDialog());
    vibeRow.addView(statusChip);

    for (int i = 0; i < vibeRow.getChildCount(); i++) touchTarget(vibeRow.getChildAt(i));
    renderVibeChips();
    Motion.install(vibeRow);
    vibeScroll.addView(vibeRow);
    promptSlot = u.column();
    promptSlot.setVisibility(View.GONE);
    u.add(root, promptSlot, 8);
    u.add(root, vibeScroll, 8);

    // 2. Balanced Together Counter Card (Clock left + Milestone Progress Ring right)
    LinearLayout clock = u.card(root, Ui.BLUE);
    ((LinearLayout.LayoutParams) clock.getLayoutParams()).topMargin = u.dp(8);
    clock.setBackground(u.shape(Ui.BLUE, 20, 0x146b5cb5));
    clock.setPadding(u.dp(14), u.dp(9), u.dp(14), u.dp(9));
    LinearLayout clockRow = u.row(10);
    clockRow.setGravity(Gravity.CENTER_VERTICAL);
    LinearLayout clockCopy = u.column();
    TextView together = u.text("Together ♡", 12, Ui.PURPLE);
    Compat.font(together, R.font.dm_sans, 600);
    clockCopy.addView(together);
    elapsed = u.title("", 18);
    elapsed.setFontFeatureSettings("tnum");
    elapsed.setSingleLine(true);
    elapsed.setEllipsize(android.text.TextUtils.TruncateAt.END);
    u.add(clockCopy, elapsed, 2);
    sinceLabel = u.text("", 10, Ui.MUTED);
    sinceLabel.setSingleLine(true);
    sinceLabel.setEllipsize(android.text.TextUtils.TruncateAt.END);
    u.add(clockCopy, sinceLabel, 3);
    clockRow.addView(clockCopy, new LinearLayout.LayoutParams(0, -2, 1));

    LinearLayout milestoneBadge = u.row(7);
    milestoneBadge.setGravity(Gravity.CENTER);
    milestoneBadge.setMinimumWidth(u.dp(136));
    milestoneBadge.setPadding(u.dp(10), u.dp(8), u.dp(10), u.dp(8));
    milestoneBadge.setBackground(u.shape(0xd1ffffff, 16, 0x1a6b5cb5));
    milestoneRing = new MilestoneRingView(activity);
    milestoneBadge.addView(milestoneRing, new LinearLayout.LayoutParams(u.dp(40), u.dp(40)));
    LinearLayout milestoneCopy = u.column();
    TextView nextWord = u.text("Next milestone", 9, Ui.MUTED);
    Compat.font(nextWord, R.font.dm_sans, 600);
    nextWord.setSingleLine(true);
    milestoneCopy.addView(nextWord);
    milestoneNextText = u.text("in 50 days", 11, 0xff6c5ce7);
    Compat.font(milestoneNextText, R.font.dm_sans, 700);
    milestoneNextText.setSingleLine(true);
    u.add(milestoneCopy, milestoneNextText, 1);
    milestoneBadge.addView(milestoneCopy, new LinearLayout.LayoutParams(-2, -2));
    clockRow.addView(milestoneBadge, new LinearLayout.LayoutParams(-2, -2));
    clock.addView(clockRow);
    clock.setContentDescription("Our time together. Open Since us.");
    clock.setOnClickListener(v -> open.open(0));

    // 3. Uniform Equal-Height 2-Column Cards: Disposable Camera & Time Vault
    LinearLayout special = u.row(10);
    LinearLayout camera = u.column();
    camera.setPadding(u.dp(12), u.dp(10), u.dp(12), u.dp(10));
    camera.setBackground(u.shape(Ui.PALE, 20, 0x1a6b5cb5));
    camera.setMinimumHeight(u.dp(88));
    LinearLayout camTop = u.row(6);
    camTop.setGravity(Gravity.CENTER_VERTICAL);
    FrameLayout camIconWrap = new FrameLayout(activity);
    camIconWrap.setBackground(u.shape(0xc8ffffff, 100));
    camIconWrap.addView(Glyph.view(activity, "camera", Ui.PURPLE), new FrameLayout.LayoutParams(u.dp(16), u.dp(16), Gravity.CENTER));
    camTop.addView(camIconWrap, new LinearLayout.LayoutParams(u.dp(30), u.dp(30)));
    camTop.addView(new View(activity), new LinearLayout.LayoutParams(0, 1, 1));
    camTop.addView(Glyph.view(activity, "arrow.up.right", 0x996b5cb5), new LinearLayout.LayoutParams(u.dp(14), u.dp(14)));
    camera.addView(camTop);
    TextView cameraName = u.text("Our disposable camera", 14, Ui.INK);
    Compat.font(cameraName, R.font.dm_sans, 600);
    cameraName.setMaxLines(2);
    u.add(camera, cameraName, 8);
    cameraSub = u.text("8 weekly shots · Sun 8 PM", 11, Ui.PURPLE);
    cameraSub.setMaxLines(2);
    u.add(camera, cameraSub, 3);
    camera.setContentDescription("Our disposable camera");
    camera.setOnClickListener(
        v -> activity.startActivity(new android.content.Intent(activity, DisposableCameraActivity.class)));
    special.addView(camera, new LinearLayout.LayoutParams(0, -1, 1));

    LinearLayout vault = u.column();
    vault.setPadding(u.dp(12), u.dp(10), u.dp(12), u.dp(10));
    vault.setBackground(u.shape(Ui.BLUE, 20, 0x1a6b5cb5));
    vault.setMinimumHeight(u.dp(88));
    LinearLayout vaultTop = u.row(6);
    vaultTop.setGravity(Gravity.CENTER_VERTICAL);
    FrameLayout vaultIconWrap = new FrameLayout(activity);
    vaultIconWrap.setBackground(u.shape(0xc8ffffff, 100));
    vaultIconWrap.addView(Glyph.view(activity, "vault", Ui.INK), new FrameLayout.LayoutParams(u.dp(16), u.dp(16), Gravity.CENTER));
    vaultTop.addView(vaultIconWrap, new LinearLayout.LayoutParams(u.dp(30), u.dp(30)));
    vaultTop.addView(new View(activity), new LinearLayout.LayoutParams(0, 1, 1));
    vaultTop.addView(Glyph.view(activity, "arrow.up.right", 0x73263451), new LinearLayout.LayoutParams(u.dp(14), u.dp(14)));
    vault.addView(vaultTop);
    TextView vaultName = u.text("Time vault", 14, Ui.INK);
    Compat.font(vaultName, R.font.dm_sans, 600);
    vaultName.setMaxLines(2);
    u.add(vault, vaultName, 8);
    vaultSub = u.text("Seal notes for later · Shared vault", 11, Ui.MUTED);
    vaultSub.setMaxLines(2);
    u.add(vault, vaultSub, 3);
    vault.setContentDescription("Time vault");
    vault.setOnClickListener(
        v -> activity.startActivity(new android.content.Intent(activity, TimeVaultActivity.class)));
    special.addView(vault, new LinearLayout.LayoutParams(0, -1, 1));
    u.add(root, special, 8);

    // Lower-priority cards follow the heart and daily question.
    loveJarSlot = u.column();
    loveJarSlot.setVisibility(View.GONE);
    u.add(root, loveJarSlot, 8);
    recapSlot = u.column();
    recapSlot.setVisibility(View.GONE);
    u.add(root, recapSlot, 8);
    momentSlot = u.column();
    momentSlot.setVisibility(View.GONE);
    u.add(root, momentSlot, 8);
    throwbackSlot = u.column();
    throwbackSlot.setVisibility(View.GONE);
    u.add(root, throwbackSlot, 8);

    // 5. Streamlined 4 shortcuts (2x2 grid, identical to iOS HomeHub)
    String[] names = {"Secret vocab", "Open when…", "Little things", "Our beginning"};
    String[] symbols = {"book", "envelope", "heart", "infinity"};
    int[] destinations = {3, 1, 2, 0};
    int columns = 2;
    LinearLayout row = null;
    for (int i = 0; i < names.length; i++) {
      if (i % columns == 0) {
        row = u.row(7);
        u.add(root, row, i == 0 ? 8 : 6);
      }
      final int destination = destinations[i];
      LinearLayout tile = u.row(7);
      tile.setGravity(Gravity.CENTER);
      tile.setMinimumHeight(u.dp(42));
      tile.setPadding(u.dp(8), 0, u.dp(8), 0);
      android.graphics.drawable.GradientDrawable surface = u.shape(Color.WHITE, 16);
      surface.setStroke(u.dp(1), 0x176b5cb5);
      tile.setBackground(
          new android.graphics.drawable.RippleDrawable(
              android.content.res.ColorStateList.valueOf(0x196b5cb5), surface, null));
      tile.addView(Glyph.view(activity, symbols[i], Ui.PURPLE), new LinearLayout.LayoutParams(u.dp(16), u.dp(16)));
      TextView label = u.text(names[i], 12, Ui.PURPLE);
      Compat.font(label, R.font.dm_sans, 600);
      label.setGravity(Gravity.CENTER);
      label.setMaxLines(1);
      label.setSingleLine(true);
      label.setEllipsize(android.text.TextUtils.TruncateAt.END);
      tile.addView(label, new LinearLayout.LayoutParams(-2, -2));
      tile.setContentDescription(names[i]);
      tile.setOnClickListener(v -> open.open(destination));
      row.addView(tile, new LinearLayout.LayoutParams(0, u.dp(42), 1));
    }

    // 6. Live Location Card (at bottom of Home Hub, identical to iOS)
    locationCard = ((MainActivity) activity).locationCard();
    u.add(root, locationCard.view(), 8);

    update();
    return root;
  }

  void send(View anchor) {
    send(anchor, "", 1);
  }

  void send(View anchor, String vibe) {
    send(anchor, vibe, 1);
  }

  private volatile long lastTapAt;

  boolean isTappingHearts() {
    return pendingWrites > 0 || android.os.SystemClock.uptimeMillis() - lastTapAt < 800;
  }

  void send(View anchor, String vibe, int amount) {
    if (closed) return;
    int add = Math.max(1, Math.min(1000, amount));
    lastTapAt = android.os.SystemClock.uptimeMillis();
    main.removeCallbacks(settle);
    main.removeCallbacks(flush);
    String who = from(), day = HeartCounts.day(System.currentTimeMillis());
    if (counts != null) {
      if (!day.equals(shownDay)) update();
      shownOwn += add;
      shownTotalAllTime += add;
      if (!shownTodayComplete) {
        shownStreak = shownStreak > 0 ? shownStreak + 1 : 1;
        shownTodayComplete = true;
      }
      renderCounts();
    }
    if (sendState != null) {
      sendState.setText("Sending");
      sendState.setVisibility(View.VISIBLE);
    }
    Motion.haptic(anchor, add > 1);
    if (Motion.enabled(activity)) {
      if (rain == null) rain = ((MainActivity) activity).hearts();
      rain.emit(anchor);
      if (add > 1) main.postDelayed(() -> { if (!closed && rain != null) rain.emit(anchor); }, 110);
    }
    pendingWrites += add;
    tapSerial++;
    for (int i = 0; i < add; i++) {
      taps.add(new String[] {who, day, i == 0 && vibe != null ? vibe : ""});
    }
    main.removeCallbacks(drainRunnable);
    if (vibe != null && !vibe.isEmpty()) {
      drainTaps();
    } else {
      main.postDelayed(drainRunnable, 160);
    }
  }

  private void drainTaps() {
    if (!writing.compareAndSet(false, true)) return;
    heartWriter.execute(
        () -> {
          do {
            Map<String, Integer> batches = new LinkedHashMap<>();
            Map<String, String> batchVibes = new LinkedHashMap<>();
            String[] tap;
            while ((tap = taps.poll()) != null) {
              String key = tap[0] + "|" + tap[1];
              batches.put(key, batches.containsKey(key) ? batches.get(key) + 1 : 1);
              if (tap.length > 2 && tap[2] != null && !tap[2].isEmpty()) batchVibes.put(key, tap[2]);
            }
            int total = 0, failed = 0;
            for (Map.Entry<String, Integer> batch : batches.entrySet()) {
              int count = batch.getValue();
              total += count;
              String[] parts = batch.getKey().split("\\|");
              String vibe = batchVibes.containsKey(batch.getKey()) ? batchVibes.get(batch.getKey()) : "";
              try {
                api.store.tapHearts(parts[0], parts[1], count, vibe);
              } catch (Exception error) {
                failed += count;
              }
            }
            final int savedCount = total, failedCount = failed;
            main.post(
                () -> {
                  pendingWrites -= savedCount;
                  if (activity.isDestroyed()) return;
                  if (failedCount > 0) {
                    if (sendState != null) sendState.setVisibility(View.GONE);
                    shownOwn = Math.max(0, shownOwn - failedCount);
                    shownTotalAllTime = Math.max(0, shownTotalAllTime - failedCount);
                    renderCounts();
                    Toast.makeText(
                            activity,
                            "Your phone couldn’t save those hearts. Please try again.",
                            Toast.LENGTH_SHORT)
                        .show();
                  }
                  if (pendingWrites == 0) {
                    if (failedCount > 0) pendingVibeId = "";
                    UniverseWidgets.updateAll(activity);
                    main.removeCallbacks(settle);
                    main.removeCallbacks(flush);
                    if (!closed) main.postDelayed(settle, 1100);
                    main.postDelayed(flush, closed ? 0 : 520);
                  }
                });
            writing.set(false);
          } while (!taps.isEmpty() && writing.compareAndSet(false, true));
        });
  }

  void awaitHeartWrites() throws Exception {
    main.removeCallbacks(drainRunnable);
    drainTaps();
    heartWriter.submit(() -> {}).get(20, java.util.concurrent.TimeUnit.SECONDS);
  }

  static long nextHeartMilestone(long total) {
    long[] marks = {100, 500, 1000, 2500, 5000, 10000, 20000, 30000, 40000, 50000, 75000, 100000, 250000, 500000, 1000000};
    for (long m : marks) if (total < m) return m;
    return ((total / 100000) + 1) * 100000;
  }

  void renderVibeChips() {
    String active = !pendingVibeId.isEmpty() ? pendingVibeId : selectedVibeId;
    for (String[] vibe : VIBES) {
      String id = vibe[0], label = vibe[2];
      TextView chip = vibeChips.get(id);
      if (chip == null) continue;
      boolean selected = id.equals(active);
      Compat.font(chip, R.font.dm_sans, selected ? 600 : 500);
      chip.setTextColor(selected ? Color.WHITE : Ui.INK);
      android.graphics.drawable.GradientDrawable bg =
          u.shape(selected ? Ui.PURPLE : Color.WHITE, 100);
      bg.setStroke(u.dp(1), selected ? Ui.PURPLE : 0x246b5cb5);
      chip.setBackground(
          new android.graphics.drawable.RippleDrawable(
              android.content.res.ColorStateList.valueOf(selected ? 0x33ffffff : 0x1f6c5ce7),
              bg,
              null));
      chip.setSelected(selected);
      chip.setContentDescription(
          selected ? "Selected mood: " + label : "Send heart vibe: " + label);
    }
  }

  void renderOwnVibe(String vibeId, String symbol, String label) {
    if (myVibeText == null) return;
    if (vibeId == null || vibeId.isEmpty()) {
      myVibeText.setVisibility(View.GONE);
      return;
    }
    myVibeText.setText("You: " + symbol + " " + label);
    myVibeText.setVisibility(View.VISIBLE);
  }

  void renderCounts() {
    if (counts == null) return;
    counts.setText("You " + shownOwn + "  ♡  " + partner() + " " + shownOther);
    streak.setText(
        "✦ " + shownStreak + " days · " + shownLives + (shownLives == 1 ? " life" : " lives"));
    streak.setContentDescription(
        "Our shared streak, "
            + shownStreak
            + " days. "
            + shownLives
            + " lives available. Long press for history.");
    if (milestoneText != null && shownTotalAllTime > 0) {
      long next = nextHeartMilestone(shownTotalAllTime);
      int[] streakMarks = {7, 14, 30, 50, 100, 150, 200, 365};
      int nextStreak = shownStreak + 50;
      for (int m : streakMarks) if (m > shownStreak) { nextStreak = m; break; }
      String targetLbl = next >= 1000 ? (next / 1000) + "k" : String.valueOf(next);
      milestoneText.setText(String.format(Locale.US, "%,d ♡ · %,d to %s · %dd to %dd", shownTotalAllTime, Math.max(0, next - shownTotalAllTime), targetLbl, Math.max(0, nextStreak - shownStreak), nextStreak));
      milestoneText.setVisibility(View.VISIBLE);
    }
    if (streakShieldBar != null && streakShieldText != null && streakShieldBtn != null) {
      long nowMs = android.os.SystemClock.uptimeMillis();
      if (cachedEtHour < 0 || nowMs - cachedEtHourAt > 60_000L) {
        cachedEtHour = Calendar.getInstance(EASTERN_TZ).get(Calendar.HOUR_OF_DAY);
        cachedEtHourAt = nowMs;
      }
      if (cachedEtHour < 20 || (shownOwn > 0 && shownOther > 0)) {
        if (streakShieldBar.getVisibility() != View.GONE) streakShieldBar.setVisibility(View.GONE);
        lastShieldMode = 0;
      } else {
        if (streakShieldBar.getVisibility() != View.VISIBLE) streakShieldBar.setVisibility(View.VISIBLE);
        if (shownOwn == 0 && shownOther == 0) {
          setIfChanged(streakShieldText, "🛡️ Past 8 PM ET · Send 1 heart so our " + shownStreak + "-day streak stays glowing — or ping " + partner() + "!");
        } else if (shownOwn == 0) {
          setIfChanged(streakShieldText, "🛡️ Send 1 heart so " + partner() + " isn’t solo today (" + shownOther + " ♡ sent) ♡");
        } else {
          setIfChanged(streakShieldText, "🛡️ You sent " + shownOwn + " ♡ today — tap to ping " + partner() + " so you aren’t solo tonight!");
        }
        int mode = shownOwn == 0 ? 1 : 2;
        if (mode != lastShieldMode) {
          lastShieldMode = mode;
          if (mode == 1) {
            streakShieldBtn.setText("Send ♡");
            streakShieldBtn.setTextColor(Color.WHITE);
            streakShieldBtn.setBackground(u.shape(Ui.PURPLE, 100));
            streakShieldBtn.setOnClickListener(v -> send(v, ""));
          } else {
            streakShieldBtn.setText("💫 Nudge");
            streakShieldBtn.setTextColor(Ui.PURPLE);
            streakShieldBtn.setBackground(u.shape(Color.WHITE, 100, 0x386b5cb5));
            streakShieldBtn.setOnClickListener(
                v -> sendNudge(v, "Don’t forget your daily heart for our " + shownStreak + "-day streak! 🛡️♡"));
          }
        }
      }
    }
  }

  JSONObject data() {
    try {
      JSONObject d = api.cached("/api/together", !api.connected());
      return d == null ? new JSONObject() : d;
    } catch (Exception e) {
      return new JSONObject();
    }
  }

  void update() {
    if (counts == null || closed || updating || pendingWrites > 0) return;
    updating = true;
    final long serial = tapSerial;
    heartWriter.execute(
        () -> {
          JSONObject d = data();
          JSONObject ledger = d.optJSONObject("hearts");
          JSONObject ownHeart = ledger == null ? null : ledger.optJSONObject(from());
          boolean queuedHeart = ownHeart != null && ownHeart.optBoolean("pending");
          JSONObject keepsakes = null, music = null, daily = null, camera = null, vaultData = null;
          try { keepsakes = api.cached("/api/keepsakes", !api.connected()); } catch (Exception ignored) {}
          try { music = api.cached("/api/music", !api.connected()); } catch (Exception ignored) {}
          try { daily = api.cached("/api/daily-memory", !api.connected()); } catch (Exception ignored) {}
          try { camera = api.cached("/api/camera", !api.connected()); } catch (Exception ignored) {}
          try { vaultData = api.cached("/api/vault", !api.connected()); } catch (Exception ignored) {}
          if (camera == null) try { camera = api.store.read("film-collection"); } catch (Exception ignored) {}
          if (keepsakes == null && bundledKeepsakes == null)
            try {
              java.io.InputStream in = activity.getAssets().open("default/keepsakes.json");
              java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
              byte[] b = new byte[4096];
              int n;
              while ((n = in.read(b)) != -1) out.write(b, 0, n);
              in.close();
              bundledKeepsakes = new JSONObject(out.toString("UTF-8"));
            } catch (Exception ignored) {
            }
          if (keepsakes == null) keepsakes = bundledKeepsakes;
          final JSONObject savedKeepsakes = keepsakes;
          final JSONObject savedMusic = music;
          final JSONObject savedDaily = daily;
          final JSONObject savedCamera = camera;
          final JSONObject savedVault = vaultData;
          main.post(
              () -> {
                updating = false;
                if (closed || counts == null || pendingWrites > 0 || serial != tapSerial) return;
                String today = SharedHeartStreak.today(d, api.connected()), own = from();
                shownDay = today;
                shownOwn = HeartCounts.count(d, today, own);
                shownOther = HeartCounts.count(d, today, partnerKey());
                long totalAll = 0;
                JSONObject heartDays = d.optJSONObject("heartDays");
                if (heartDays != null) {
                  Iterator<String> it = heartDays.keys();
                  while (it.hasNext()) {
                    String k = it.next();
                    totalAll += HeartCounts.count(d, k, "me") + HeartCounts.count(d, k, "asechka");
                  }
                }
                shownTotalAllTime = totalAll;
                SharedHeartStreak shared = SharedHeartStreak.calculate(d, today);
                shownStreak = shared.days;
                shownLives = shared.lives;
                shownTodayComplete = shared.todayComplete;
                renderCounts();
                if (sendState != null && (queuedHeart || sendState.getVisibility() == View.VISIBLE)) {
                  setIfChanged(sendState, queuedHeart ? ApiClient.saveLabel(d) : "Saved");
                  sendState.setVisibility(View.VISIBLE);
                }

                // Partner & own active vibes (within 24 hours, matching backend)
                JSONObject vibes = d.optJSONObject("heartVibes");
                JSONObject partnerVibe = vibes == null ? null : vibes.optJSONObject(partnerKey());
                if (partnerVibe != null && !partnerVibe.optString("vibe").isEmpty()) {
                  long sentMs = Dates.instantOrZero(partnerVibe.optString("sentAt"));
                  if (sentMs <= 0 || System.currentTimeMillis() - sentMs <= 24L * 3600L * 1000L) {
                    String[] meta = vibeMeta(partnerVibe.optString("vibe"));
                    String sym = partnerVibe.optString("symbol", meta[0]);
                    String lbl = partnerVibe.optString("label", meta[1]);
                    partnerVibeText.setText(sym + " " + partner() + " sent “" + lbl + "”");
                    partnerVibeText.setVisibility(View.VISIBLE);
                  } else {
                    partnerVibeText.setVisibility(View.GONE);
                  }
                } else {
                  partnerVibeText.setVisibility(View.GONE);
                }
                JSONObject ownVibe = vibes == null ? null : vibes.optJSONObject(own);
                String activeOwnId = "", activeOwnSym = "", activeOwnLbl = "";
                if (ownVibe != null && !ownVibe.optString("vibe").isEmpty()) {
                  long sentMs = Dates.instantOrZero(ownVibe.optString("sentAt"));
                  if (sentMs <= 0 || System.currentTimeMillis() - sentMs <= 24L * 3600L * 1000L) {
                    activeOwnId = ownVibe.optString("vibe");
                    String[] meta = vibeMeta(activeOwnId);
                    activeOwnSym = ownVibe.optString("symbol", meta[0]);
                    activeOwnLbl = ownVibe.optString("label", meta[1]);
                  }
                }
                selectedVibeId = activeOwnId;
                if (pendingVibeId.equals(activeOwnId) || pendingWrites == 0) pendingVibeId = "";
                String shownOwnId = !pendingVibeId.isEmpty() ? pendingVibeId : selectedVibeId;
                if (!shownOwnId.isEmpty()) {
                  String[] shownMeta =
                      shownOwnId.equals(activeOwnId) && !activeOwnLbl.isEmpty()
                          ? new String[] {activeOwnSym, activeOwnLbl}
                          : vibeMeta(shownOwnId);
                  renderOwnVibe(shownOwnId, shownMeta[0], shownMeta[1]);
                } else {
                  renderOwnVibe("", "", "");
                }
                renderVibeChips();

                // Partner & own custom status notes (within 24 hours)
                JSONObject statusNotes = d.optJSONObject("statusNotes");
                JSONObject partnerStatus = statusNotes == null ? null : statusNotes.optJSONObject(partnerKey());
                if (partnerStatusText != null) {
                  String pTxt = partnerStatus == null ? "" : partnerStatus.optString("text", "").trim();
                  long pMs = partnerStatus == null ? 0 : Dates.instantOrZero(partnerStatus.optString("sentAt"));
                  if (!pTxt.isEmpty() && (pMs <= 0 || System.currentTimeMillis() - pMs <= 24L * 3600L * 1000L)) {
                    partnerStatusText.setText("💬 " + partner() + ": “" + pTxt + "”");
                    partnerStatusText.setVisibility(View.VISIBLE);
                  } else {
                    partnerStatusText.setVisibility(View.GONE);
                  }
                }
                JSONObject ownStatus = statusNotes == null ? null : statusNotes.optJSONObject(own);
                if (myStatusText != null) {
                  String mTxt = ownStatus == null ? "" : ownStatus.optString("text", "").trim();
                  long mMs = ownStatus == null ? 0 : Dates.instantOrZero(ownStatus.optString("sentAt"));
                  if (!mTxt.isEmpty() && (mMs <= 0 || System.currentTimeMillis() - mMs <= 24L * 3600L * 1000L)) {
                    myStatusText.setText("💬 You: “" + mTxt + "”");
                    myStatusText.setVisibility(View.VISIBLE);
                  } else {
                    myStatusText.setVisibility(View.GONE);
                  }
                }

                // Incoming partner nudge toast + floating heart burst
                JSONObject nudges = d.optJSONObject("nudges");
                JSONObject partnerNudge = nudges == null ? null : nudges.optJSONObject(partnerKey());
                if (partnerNudge != null) {
                  String nId = partnerNudge.optString("id", "");
                  if (!nId.isEmpty() && !lastSeenNudgeId.isEmpty() && !nId.equals(lastSeenNudgeId)) {
                    if (Motion.enabled(activity)) {
                      if (rain == null) rain = ((MainActivity) activity).hearts();
                      rain.emit(counts);
                    }
                    Motion.haptic(counts, true);
                    Toast.makeText(
                            activity,
                            "💫 " + partner() + " nudged you: “" + partnerNudge.optString("text", "Thinking of you right now 💫") + "”",
                            Toast.LENGTH_LONG)
                        .show();
                  }
                  if (!nId.isEmpty()) lastSeenNudgeId = nId;
                }

                // Camera subtitle badge (matches server/camera-store.js rolls array)
                if (cameraSub != null && savedCamera != null) {
                  JSONArray rolls = savedCamera.optJSONArray("rolls");
                  JSONObject activeRoll = null;
                  if (rolls != null) {
                    for (int i = rolls.length() - 1; i >= 0; i--) {
                      JSONObject candidate = rolls.optJSONObject(i);
                      if (candidate != null && (candidate.isNull("developedAt") || candidate.optString("developedAt").isEmpty())) {
                        activeRoll = candidate;
                        break;
                      }
                    }
                  }
                  if (activeRoll != null) {
                    int cap = activeRoll.optInt("capacity", 8);
                    JSONArray shotList = activeRoll.optJSONArray("shots");
                    int count = shotList == null ? 0 : shotList.length();
                    boolean ready = activeRoll.optBoolean("sundayReady") || count >= cap;
                    if (ready) cameraSub.setText("Roll ready to develop! ✨");
                    else if (count > 0) {
                      String lastBy = activeRoll.optString("lastShotActor", "");
                      boolean partnerShot = !lastBy.isEmpty() && !lastBy.equals(actorId());
                      cameraSub.setText(count + "/" + cap + " shots" + (partnerShot ? " · " + partner() + " shot ✨" : " · Sun 8 PM"));
                    } else cameraSub.setText(cap + " weekly shots · Sun 8 PM");
                  } else {
                    cameraSub.setText("8 weekly shots · Sun 8 PM");
                  }
                }

                // Vault subtitle badge
                if (vaultSub != null && savedVault != null) {
                  JSONArray vaults = savedVault.optJSONArray("vaults");
                  int readyCount = 0, lockedCount = 0;
                  long soonestMs = Long.MAX_VALUE;
                  if (vaults != null) {
                    for (int i = 0; i < vaults.length(); i++) {
                      JSONObject v = vaults.optJSONObject(i);
                      if (v == null) continue;
                      if (v.optBoolean("ready")) readyCount++;
                      else {
                        lockedCount++;
                        long ms = Dates.instant(v.optString("opensAt"));
                        if (ms > 0 && ms < soonestMs) soonestMs = ms;
                      }
                    }
                  }
                  if (readyCount > 0) vaultSub.setText(readyCount + " ready to open ✨");
                  else if (lockedCount > 0) {
                    if (soonestMs < Long.MAX_VALUE) {
                      long daysLeft = Math.max(0, (long) Math.ceil((soonestMs - System.currentTimeMillis()) / 86400000.0));
                      if (daysLeft <= 1) vaultSub.setText(lockedCount + " locked · Opens soon");
                      else if (daysLeft <= 14) vaultSub.setText(lockedCount + " locked · In " + daysLeft + "d");
                      else {
                        java.text.SimpleDateFormat sdf = new java.text.SimpleDateFormat("MMM d", Locale.US);
                        sdf.setTimeZone(TimeZone.getTimeZone("America/New_York"));
                        vaultSub.setText(lockedCount + " locked · Opens " + sdf.format(new Date(soonestMs)));
                      }
                    } else vaultSub.setText(lockedCount + (lockedCount == 1 ? " capsule sealed" : " capsules sealed"));
                  } else vaultSub.setText("Seal notes for later · Shared vault");
                }

                // Clock + Next Milestone Ring
                JSONObject since = savedKeepsakes == null ? null : savedKeepsakes.optJSONObject("since");
                long start = since == null ? 0 : Dates.instant(since.optString("startedAt"));
                cachedStartMs = start;
                long seconds = start <= 0 ? 0 : Math.max(0, (System.currentTimeMillis() - start) / 1000);
                long days = seconds / 86400;
                setIfChanged(
                    elapsed,
                    String.format(
                        Locale.US,
                        "%d days · %02d:%02d:%02d",
                        days,
                        seconds / 3600 % 24,
                        seconds / 60 % 60,
                        seconds % 60));
                setIfChanged(
                    sinceLabel,
                    start <= 0
                        ? "Set our beginning in Since us"
                        : "Since " + shortBeginning(start) + " · ET");
                if (milestoneRing != null && milestoneNextText != null) {
                  long[] marks = {50, 100, 150, 180, 200, 250, 300, 365, 500, 730, 1000, 1095, 1460, 1825};
                  long prev = 0, next = ((days / 365) + 1) * 365;
                  for (long mk : marks) {
                    if (mk > days) { next = mk; break; }
                    prev = mk;
                  }
                  long rem = Math.max(1, next - days);
                  float prog = (float) (days - prev) / (float) Math.max(1, next - prev);
                  String mLbl = next == 365 ? "1 yr" : (next % 365 == 0 ? (next / 365) + "y" : next + "d");
                  milestoneRing.setState(prog, mLbl);
                  setIfChanged(milestoneNextText, "in " + rem + (rem == 1 ? " day" : " days"));
                }

                // Dynamic cards (rebuilt only when their content signature changes)
                renderDigest(d);
                renderDailyPrompt(d);
                renderMonthlyRecap(d);
                renderLoveJar(d);
                renderMomentSong(savedMusic);
                renderThrowbacks(savedDaily);
              });
        });
  }

  private String actorId() {
    return from().equals("asechka") ? "asnat" : "youssef";
  }

  private void touchTarget(View view) {
    view.setMinimumHeight(u.dp(48));
    view.setMinimumWidth(u.dp(48));
    view.setFocusable(true);
    if (view instanceof TextView) ((TextView) view).setGravity(Gravity.CENTER);
  }

  private void renderDailyPrompt(JSONObject d) {
    if (promptSlot == null) return;
    JSONObject prompt = d.optJSONObject("dailyPrompt");
    String day = prompt == null ? "" : prompt.optString("day", "");
    boolean alreadySaved = !day.isEmpty() && activity.getSharedPreferences("preferences", 0).getBoolean("prompt-saved:" + day, false);
    String sig = (prompt == null ? "none" : prompt.toString()) + "|" + actorId() + "|" + alreadySaved;
    if (sig.equals(lastPromptSignature)) return;
    lastPromptSignature = sig;
    String draft = replyDraft != null && day.equals(draftDay) && actorId().equals(draftActor)
        ? replyDraft.getText().toString() : "";
    boolean editing = replyDraft != null && replyDraft.hasFocus();
    replyDraft = null;
    promptSlot.removeAllViews();
    if (prompt == null) {
      promptSlot.setVisibility(View.GONE);
      return;
    }
    String question = prompt.optString("prompt", prompt.optString("question", ""));
    if (question.isEmpty()) {
      promptSlot.setVisibility(View.GONE);
      return;
    }
    promptSlot.setVisibility(View.VISIBLE);
    LinearLayout card = u.card(promptSlot, Color.WHITE);
    ((LinearLayout.LayoutParams) card.getLayoutParams()).topMargin = 0;
    LinearLayout promptHead = u.row(8);
    promptHead.setGravity(Gravity.CENTER_VERTICAL);
    String customBy = prompt.isNull("customBy") ? "" : prompt.optString("customBy", "");
    String qHeading = "TODAY’S 1-TAP QUESTION" + (customBy.isEmpty() ? "" : " · BY " + SocialFeed.nameOf(customBy).toUpperCase(Locale.US));
    promptHead.addView(u.label(qHeading), new LinearLayout.LayoutParams(0, -2, 1));
    final JSONArray history = prompt.optJSONArray("history");
    final JSONArray customQueue = prompt.optJSONArray("customQueue");
    int histCount = history == null ? 0 : history.length();
    int customCount = customQueue == null ? 0 : customQueue.length();
    String linkLabel = histCount > 0 ? "Archive (" + histCount + ") & Ask" + (customCount > 0 ? " (" + customCount + ")" : "") + " ↗" : "Ask custom & Archive ↗";
    TextView pastLink = u.text(linkLabel, 11, Ui.PURPLE);
    Compat.font(pastLink, R.font.dm_sans, 600);
    touchTarget(pastLink);
    pastLink.setOnClickListener(v -> openPromptHistoryDialog(history, customQueue));
    promptHead.addView(pastLink);
    card.addView(promptHead);
    u.add(card, u.title(question, 18), 6);
    String myActor = actorId(), otherActor = myActor.equals("asnat") ? "youssef" : "asnat";
    JSONObject answers = prompt.optJSONObject("answers");
    JSONObject mine = answers == null ? null : answers.optJSONObject(myActor);
    JSONObject theirs = answers == null ? null : answers.optJSONObject(otherActor);
    String myText = mine == null || mine.isNull("text") ? "" : mine.optString("text", "").trim();
    String theirText = theirs == null || theirs.isNull("text") ? "" : theirs.optString("text", "").trim();
    boolean revealed = prompt.optBoolean("revealed") && !myText.isEmpty() && !theirText.isEmpty();
    boolean minePending = mine != null && mine.optBoolean("pending");
    boolean partnerAnswered = theirs != null && (theirs.optBoolean("answered") || !theirText.isEmpty());

    if (!myText.isEmpty()) {
      u.add(card, u.text("You: " + myText, 14, Ui.INK), 10);
    }
    if (minePending) {
      u.add(card, u.text("Waiting for connection · Your reply is on this phone", 13, Ui.PURPLE), 8);
    } else if (revealed) {
      u.add(card, u.text(partner() + ": " + theirText, 14, Ui.PURPLE), 6);
      if (!alreadySaved) {
        Button saveBtn = u.button("Save both answers to Quotes ♡", false, () -> savePromptToQuotes(day, question, myText, theirText));
        u.add(card, saveBtn, 10);
      } else {
        u.add(card, u.text("Saved to Quotes on this phone ♡", 12, Ui.PURPLE), 8);
      }
    } else if (partnerAnswered && !myText.isEmpty()) {
      u.add(card, u.text("Both replies are in. Reconnect to reveal them.", 13, Ui.PURPLE), 8);
    } else if (partnerAnswered) {
      u.add(card, u.text(partner() + " answered — reply to reveal ✨", 13, Ui.PURPLE), 8);
    } else if (!myText.isEmpty()) {
      u.add(card, u.text("Waiting for " + partner() + "’s reply…", 13, Ui.MUTED), 8);
    }

    if (myText.isEmpty()) {
      LinearLayout row = u.row(8);
      EditText input = u.input("Your answer…", draft, 400, false);
      replyDraft = input;
      draftDay = day;
      draftActor = myActor;
      if (editing && !draft.isEmpty()) {
        input.requestFocus();
        input.setSelection(input.length());
      }
      row.addView(input, new LinearLayout.LayoutParams(0, -2, 1));
      Button submit = u.button("Reply", true, () -> {
        String text = input.getText().toString().trim();
        if (text.isEmpty() || promptSubmitting) return;
        submitPromptAnswer(day, text);
      });
      row.addView(submit, new LinearLayout.LayoutParams(-2, -2));
      u.add(card, row, 10);
    } else {
      Button editBtn = u.textButton("Edit your reply", () -> {
        EditText edit = u.input("Your answer…", myText, 400, true);
        new AlertDialog.Builder(activity)
            .setTitle("Today’s question")
            .setMessage(question)
            .setView(edit)
            .setNegativeButton("Cancel", null)
            .setPositiveButton("Save", (dlg, w) -> {
              String text = edit.getText().toString().trim();
              if (!text.isEmpty()) submitPromptAnswer(day, text);
            })
            .show();
      });
      u.add(card, editBtn, 4);
    }
  }

  private void sendChange(String path, JSONObject body, Runnable onStored, Runnable onFinished) {
    heartWriter.execute(() -> {
      String state;
      try {
        JSONObject result = api.post(path, body);
        state = ApiClient.saveLabel(result);
      } catch (Exception failure) {
        state = "Couldn’t send · Check Saved changes or try again";
      }
      String label = state;
      main.post(() -> {
        if (closed || activity.isDestroyed()) return;
        if (onFinished != null) onFinished.run();
        if (!label.startsWith("Couldn’t") && onStored != null) onStored.run();
        Toast.makeText(activity, label, Toast.LENGTH_SHORT).show();
        lastPromptSignature = "";
        update();
        flush.run();
      });
    });
  }

  private void submitPromptAnswer(String day, String text) {
    if (promptSubmitting) return;
    promptSubmitting = true;
    sendChange("/api/together", OfflineStore.json("action", "answerPrompt", "actor", actorId(),
        "day", day, "text", text, "operationId", UUID.randomUUID().toString()),
        null, () -> promptSubmitting = false);
  }

  void sendNudge(View anchor, String customText) {
    Motion.haptic(anchor, true);
    if (Motion.enabled(activity)) {
      if (rain == null) rain = ((MainActivity) activity).hearts();
      rain.emit(anchor);
    }
    final String text = (customText == null || customText.trim().isEmpty()) ? "Thinking of you right now 💫" : customText.trim();
    sendChange("/api/together", OfflineStore.json("action", "sendNudge", "from", from(),
        "text", text, "operationId", UUID.randomUUID().toString()), null, null);
  }

  void openStatusNoteDialog() {
    JSONObject d = data();
    JSONObject notes = d.optJSONObject("statusNotes");
    JSONObject ownNote = notes == null ? null : notes.optJSONObject(from());
    String current = ownNote == null ? "" : ownNote.optString("text", "").trim();
    LinearLayout box = u.column();
    box.setPadding(u.dp(18), u.dp(10), u.dp(18), u.dp(6));
    EditText input = u.input("e.g. In class til 4 📚 (up to 80 chars)", current, 80, false);
    HorizontalScrollView presetScroll = new HorizontalScrollView(activity);
    presetScroll.setHorizontalScrollBarEnabled(false);
    LinearLayout presetRow = u.row(6);
    for (final String preset : new String[] {
      "In class til 4 📚",
      "Studying right now ☕",
      "Heading home soon 🚗",
      "Free to call whenever 📞",
      "About to sleep 🌙"
    }) {
      TextView chip = u.text(preset, 11, Ui.INK);
      chip.setPadding(u.dp(10), u.dp(6), u.dp(10), u.dp(6));
      chip.setBackground(u.shape(Color.WHITE, 100, 0x246b5cb5));
      chip.setOnClickListener(v -> { input.setText(preset); input.setSelection(preset.length()); });
      presetRow.addView(chip);
    }
    presetScroll.addView(presetRow);
    box.addView(presetScroll);
    u.add(box, input, 10);
    new AlertDialog.Builder(activity)
        .setTitle("Your mini status line 💬")
        .setView(box)
        .setNeutralButton("Clear", (dlg, w) -> saveStatusNote(""))
        .setNegativeButton("Cancel", null)
        .setPositiveButton("Save ♡", (dlg, w) -> saveStatusNote(input.getText().toString().trim()))
        .show();
  }

  private void saveStatusNote(String text) {
    final String clean = text == null ? "" : (text.length() > 80 ? text.substring(0, 80) : text);
    sendChange("/api/together", OfflineStore.json("action", "setStatusNote", "from", from(),
        "text", clean, "operationId", UUID.randomUUID().toString()),
        null, () -> UniverseWidgets.updateAll(activity));
  }

  private void renderDigest(JSONObject d) {
    if (digestSlot == null) return;
    if (d == null) {
      lastDigestSignature = null;
      digestSlot.setVisibility(View.GONE);
      return;
    }
    String myActor = actorId(), otherActor = myActor.equals("asnat") ? "youssef" : "asnat";
    ArrayList<String> events = new ArrayList<>();
    int unreadNotes = 0;
    JSONArray msgs = d.optJSONArray("messages");
    if (msgs != null) {
      for (int i = 0; i < msgs.length(); i++) {
        JSONObject m = msgs.optJSONObject(i);
        if (m != null && myActor.equals(m.optString("to")) && m.isNull("closedAt")) {
          unreadNotes++;
          events.add("note:" + m.optString("id"));
        }
      }
    }
    int newVoices = 0;
    JSONArray voices = d.optJSONArray("voiceNotes");
    if (voices != null) {
      for (int i = 0; i < voices.length(); i++) {
        JSONObject v = voices.optJSONObject(i);
        if (v == null || !myActor.equals(v.optString("to"))) continue;
        JSONObject lb = v.optJSONObject("listenedBy");
        if (lb == null || lb.isNull(myActor) || lb.optString(myActor).isEmpty()) {
          newVoices++;
          events.add("voice:" + v.optString("id"));
        }
      }
    }
    JSONObject prompt = d.optJSONObject("dailyPrompt");
    JSONObject ans = prompt == null ? null : prompt.optJSONObject("answers");
    boolean partnerAnswered = ans != null
        && ans.optJSONObject(otherActor) != null && ans.optJSONObject(otherActor).optBoolean("answered")
        && (ans.optJSONObject(myActor) == null || !ans.optJSONObject(myActor).optBoolean("answered"));
    JSONObject spin = d.optJSONObject("dateSpin");
    String spinTitle = "";
    if (spin != null && !spin.optString("title").isEmpty()) {
      try {
        long spinMs = Dates.instant(spin.optString("pickedAt", ""));
        if (spinMs > 0 && System.currentTimeMillis() - spinMs < 36L * 3600L * 1000L) spinTitle = spin.optString("title");
      } catch (Exception ignored) {}
    }
    if (partnerAnswered) events.add("question:" + prompt.optString("day") + ":"
        + ans.optJSONObject(otherActor).optString("answeredAt"));
    if (!spinTitle.isEmpty()) events.add("spin:" + spin.optString("id") + ":" + spin.optString("pickedAt"));
    Collections.sort(events);
    String key = "digest-dismissed:" + myActor;
    String sig = OfflineStore.hash(events.toString());
    if (sig.equals(lastDigestSignature)) return;
    lastDigestSignature = sig;
    digestSlot.removeAllViews();
    if (events.isEmpty() || sig.equals(activity.getSharedPreferences("preferences", 0).getString(key, ""))) {
      digestSlot.setVisibility(View.GONE);
      return;
    }
    digestSlot.setVisibility(View.VISIBLE);
    LinearLayout card = u.card(digestSlot, Ui.PALE);
    ((LinearLayout.LayoutParams) card.getLayoutParams()).topMargin = 0;
    ((LinearLayout.LayoutParams) card.getLayoutParams()).bottomMargin = u.dp(6);
    card.setBackground(u.shape(Ui.PALE, 18, 0x266b5cb5));
    card.setPadding(u.dp(12), u.dp(10), u.dp(12), u.dp(10));
    LinearLayout head = u.row(8);
    head.addView(u.label("SINCE YOU WERE LAST HERE"), new LinearLayout.LayoutParams(0, -2, 1));
    TextView dismissBtn = u.text("Caught up ✓", 11, Ui.PURPLE);
    Compat.font(dismissBtn, R.font.dm_sans, 600);
    touchTarget(dismissBtn);
    dismissBtn.setOnClickListener(v -> {
      activity.getSharedPreferences("preferences", 0).edit().putString(key, sig).apply();
      digestSlot.setVisibility(View.GONE);
    });
    head.addView(dismissBtn);
    card.addView(head);
    HorizontalScrollView chipScroll = new HorizontalScrollView(activity);
    chipScroll.setHorizontalScrollBarEnabled(false);
    LinearLayout chips = u.row(6);
    if (unreadNotes > 0) {
      TextView chip = u.text("💌 " + unreadNotes + " Love Jar " + (unreadNotes == 1 ? "note" : "notes"), 11, Ui.INK);
      Compat.font(chip, R.font.dm_sans, 600);
      chip.setPadding(u.dp(10), u.dp(5), u.dp(10), u.dp(5));
      chip.setBackground(u.shape(Color.WHITE, 100));
      chip.setOnClickListener(v -> { if (activity instanceof MainActivity) ((MainActivity) activity).openLoveJar(); });
      chips.addView(chip);
    }
    if (newVoices > 0) {
      TextView chip = u.text("🎙️ " + newVoices + " new voice " + (newVoices == 1 ? "note" : "notes"), 11, Ui.PURPLE);
      Compat.font(chip, R.font.dm_sans, 600);
      chip.setPadding(u.dp(10), u.dp(5), u.dp(10), u.dp(5));
      chip.setBackground(u.shape(Color.WHITE, 100));
      chip.setOnClickListener(v -> VoiceNotesDialog.show(activity, api, actorId(), this::update));
      chips.addView(chip);
    }
    if (partnerAnswered) {
      TextView chip = u.text("💭 " + partner() + " answered today’s question", 11, Ui.PURPLE);
      Compat.font(chip, R.font.dm_sans, 600);
      chip.setPadding(u.dp(10), u.dp(5), u.dp(10), u.dp(5));
      chip.setBackground(u.shape(Color.WHITE, 100));
      chip.setOnClickListener(v -> {
        if (replyDraft != null) replyDraft.requestFocus();
        if (promptSlot != null) promptSlot.requestRectangleOnScreen(
            new Rect(0, 0, promptSlot.getWidth(), promptSlot.getHeight()), true);
      });
      chips.addView(chip);
    }
    if (!spinTitle.isEmpty()) {
      TextView chip = u.text("🎲 Tonight’s pick: " + spinTitle, 11, Ui.INK);
      Compat.font(chip, R.font.dm_sans, 600);
      chip.setPadding(u.dp(10), u.dp(5), u.dp(10), u.dp(5));
      chip.setBackground(u.shape(Color.WHITE, 100));
      chip.setOnClickListener(v -> ((MainActivity) activity).openDateNight());
      chips.addView(chip);
    }
    for (int i = 0; i < chips.getChildCount(); i++) touchTarget(chips.getChildAt(i));
    chipScroll.addView(chips);
    u.add(card, chipScroll, 8);
  }

  private void renderMonthlyRecap(JSONObject d) {
    if (recapSlot == null) return;
    JSONObject recap = d == null ? null : d.optJSONObject("monthlyRecap");
    String sig = recap == null ? "none" : recap.toString();
    if (sig.equals(lastRecapSignature)) return;
    lastRecapSignature = sig;
    recapSlot.removeAllViews();
    if (recap == null) {
      recapSlot.setVisibility(View.GONE);
      return;
    }
    recapSlot.setVisibility(View.VISIBLE);
    LinearLayout card = u.card(recapSlot, Color.WHITE);
    ((LinearLayout.LayoutParams) card.getLayoutParams()).topMargin = 0;
    card.setBackground(u.shape(Color.WHITE, 18, 0xffe6e2f5));
    card.setPadding(u.dp(14), u.dp(12), u.dp(14), u.dp(12));
    LinearLayout head = u.row(8);
    head.addView(u.label("OUR MONTH · " + recap.optString("label", "").toUpperCase(Locale.US)), new LinearLayout.LayoutParams(0, -2, 1));
    head.addView(u.text(recap.optInt("activeDays", 0) + " active days", 11, Ui.MUTED));
    card.addView(head);
    Button toggle = u.textButton(recapExpanded ? "Hide recap" : "Show recap", null);
    u.add(card, toggle, 2);
    LinearLayout details = u.column();
    details.setVisibility(recapExpanded ? View.VISIBLE : View.GONE);
    u.add(card, details, 0);
    toggle.setOnClickListener(v -> {
      recapExpanded = !recapExpanded;
      Motion.layout(card);
      details.setVisibility(recapExpanded ? View.VISIBLE : View.GONE);
      toggle.setText(recapExpanded ? "Hide recap" : "Show recap");
    });
    JSONObject h = recap.optJSONObject("hearts");
    long heartsTotal = h == null ? 0 : h.optLong("total", 0);
    int qDays = recap.optInt("promptDays", 0);
    int notesTotal = recap.optInt("loveNotes", 0) + recap.optInt("voiceNotes", 0);
    int datesDone = recap.optInt("completedPlans", 0) + recap.optInt("completedDates", 0);
    LinearLayout grid = u.row(6);
    String[][] tiles = {
      {String.format(Locale.US, "%,d", heartsTotal), "Hearts ♡"},
      {String.valueOf(qDays), "Q&A days"},
      {String.valueOf(notesTotal), "Notes & voice"},
      {String.valueOf(datesDone), "Dates done"}
    };
    for (String[] t : tiles) {
      LinearLayout tile = u.column();
      tile.setGravity(Gravity.CENTER);
      tile.setPadding(u.dp(6), u.dp(7), u.dp(6), u.dp(7));
      tile.setBackground(u.shape(Ui.BG, 12));
      TextView val = u.text(t[0], 13, Ui.PURPLE);
      Compat.font(val, R.font.dm_sans, 700);
      val.setGravity(Gravity.CENTER);
      TextView lbl = u.text(t[1], 9, Ui.MUTED);
      lbl.setGravity(Gravity.CENTER);
      tile.addView(val);
      u.add(tile, lbl, 2);
      grid.addView(tile, new LinearLayout.LayoutParams(0, -2, 1));
    }
    u.add(details, grid, 8);
    JSONObject best = recap.optJSONObject("bestDay");
    if (best != null && !best.optString("day").isEmpty()) {
      u.add(details, u.text("Biggest day: " + best.optString("day") + " · " + String.format(Locale.US, "%,d", best.optLong("total", 0)) + " ♡", 11, Ui.MUTED), 7);
    }
  }

  private void openPromptHistoryDialog(JSONArray history, JSONArray customQueue) {
    Dialog dialog = u.fullScreenDialog();
    LinearLayout outer = u.column();
    outer.setBackgroundColor(Ui.BG);
    u.applyWindowInsets(outer, 0, 8, 0, 0);
    LinearLayout header = u.row(8);
    header.setPadding(u.dp(20), u.dp(10), u.dp(20), u.dp(10));
    LinearLayout titles = u.column();
    titles.addView(u.label("DAILY QUESTION"));
    u.add(titles, u.title("Custom Questions & Archive", 20), 2);
    header.addView(titles, new LinearLayout.LayoutParams(0, -2, 1));
    header.addView(u.pillButton("Done", false, dialog::dismiss));
    outer.addView(header);

    LinearLayout body = u.column();
    body.setPadding(u.dp(20), u.dp(6), u.dp(20), u.dp(28));
    LinearLayout form = u.card(body, Color.WHITE);
    ((LinearLayout.LayoutParams) form.getLayoutParams()).topMargin = 0;
    form.addView(u.label("ASK A CUSTOM QUESTION"));
    u.add(form, u.text("A new day starts at midnight Eastern. We keep up to 60 days with answers and 30 queued questions.", 13, Ui.MUTED), 6);
    EditText qInput = u.input("Write a question for both of us to answer…", "", 240, true);
    CheckBox todayBox = new CheckBox(activity);
    todayBox.setText("Use for today right now (if unanswered)");
    todayBox.setTextColor(Ui.INK);
    Button addBtn = u.button("Add custom question ♡", true, null);
    addBtn.setOnClickListener(v -> {
      String qText = qInput.getText().toString().trim();
      if (qText.length() < 3) {
        qInput.setError("Use at least three characters.");
        return;
      }
      addBtn.setEnabled(false);
      sendChange("/api/together", OfflineStore.json("action", "addCustomPrompt", "actor", actorId(),
          "text", qText, "forToday", todayBox.isChecked(), "operationId", UUID.randomUUID().toString()),
          dialog::dismiss, () -> addBtn.setEnabled(true));
    });
    u.add(form, qInput, 8);
    u.add(form, todayBox, 6);
    u.add(form, addBtn, 10);

    if (customQueue != null && customQueue.length() > 0) {
      u.add(body, u.label("UPCOMING CUSTOM QUESTIONS (" + customQueue.length() + ")"), 18);
      for (int i = 0; i < customQueue.length(); i++) {
        JSONObject q = customQueue.optJSONObject(i);
        if (q == null) continue;
        final String qId = q.optString("id");
        LinearLayout qCard = u.card(body, Color.WHITE);
        LinearLayout qRow = u.row(8);
        LinearLayout qLeft = u.column();
        qLeft.addView(u.text("Asked by " + SocialFeed.nameOf(q.optString("by")), 11, Ui.PURPLE));
        u.add(qLeft, u.text(q.optString("text"), 14, Ui.INK), 4);
        qRow.addView(qLeft, new LinearLayout.LayoutParams(0, -2, 1));
        qRow.addView(u.textButton("Remove", () -> sendChange("/api/together",
            OfflineStore.json("action", "removeCustomPrompt", "actor", actorId(), "id", qId,
                "operationId", UUID.randomUUID().toString()), dialog::dismiss, null)));
        qCard.addView(qRow);
      }
    }

    u.add(body, u.label("PAST ANSWERS ARCHIVE"), 18);
    if (history == null || history.length() == 0) {
      u.add(body, u.text("As we answer daily questions together, our past answers will collect here. ♡", 14, Ui.MUTED), 8);
    } else {
      for (int i = 0; i < history.length(); i++) {
        JSONObject item = history.optJSONObject(i);
        if (item == null) continue;
        String day = item.optString("day", "");
        String q = item.optString("prompt", "");
        JSONObject ans = item.optJSONObject("answers");
        String a = !item.isNull("asnat") && !item.optString("asnat", "").trim().isEmpty()
            ? item.optString("asnat", "").trim()
            : (ans != null && !ans.isNull("asnat") ? ans.optString("asnat", "").trim() : "");
        String y = !item.isNull("youssef") && !item.optString("youssef", "").trim().isEmpty()
            ? item.optString("youssef", "").trim()
            : (ans != null && !ans.isNull("youssef") ? ans.optString("youssef", "").trim() : "");
        LinearLayout hCard = u.card(body, Color.WHITE);
        hCard.addView(u.text(day, 11, Ui.PURPLE));
        u.add(hCard, u.title(q, 15), 4);
        if (!a.isEmpty()) u.add(hCard, u.text("Asnat: “" + a + "”", 14, Ui.INK), 6);
        if (!y.isEmpty()) u.add(hCard, u.text("Youssef: “" + y + "”", 14, Ui.PURPLE), 4);
      }
    }
    outer.addView(u.scroll(body), new LinearLayout.LayoutParams(-1, 0, 1));
    dialog.setContentView(outer);
    dialog.show();
    outer.requestApplyInsets();
    if (dialog.getWindow() != null) dialog.getWindow().setLayout(-1, -1);
  }

  private void savePromptToQuotes(String day, String question, String myText, String partnerText) {
    String you = actorId().equals("youssef") ? "Youssef" : "Asnat";
    String body = question + "\n" + you + ": “" + myText + "”\n" + partner() + ": “" + partnerText + "”";
    if (savingQuote) return;
    savingQuote = true;
    sendChange("/api/memories", OfflineStore.json("action", "addQuote", "text", body,
        "note", "Daily question · " + day, "date", day, "author", actorId(),
        "operationId", UUID.randomUUID().toString()),
        () -> activity.getSharedPreferences("preferences", 0).edit()
            .putBoolean("prompt-saved:" + day, true).apply(), () -> savingQuote = false);
  }

  private void renderLoveJar(JSONObject d) {
    if (loveJarSlot == null) return;
    JSONArray msgs = d.optJSONArray("messages");
    ArrayList<JSONObject> pinned = new ArrayList<>();
    if (msgs != null) {
      for (int i = 0; i < msgs.length(); i++) {
        JSONObject m = msgs.optJSONObject(i);
        if (m != null && "jar".equals(m.optString("mode")) && m.optBoolean("pinned")) pinned.add(m);
      }
    }
    StringBuilder sig = new StringBuilder();
    for (JSONObject m : pinned) sig.append(m.optString("id")).append(':').append(m.optString("text", m.optString("preview"))).append('|');
    if (sig.toString().equals(lastJarSignature)) return;
    lastJarSignature = sig.toString();
    loveJarSlot.removeAllViews();
    if (pinned.isEmpty()) {
      loveJarSlot.setVisibility(View.GONE);
      return;
    }
    loveJarSlot.setVisibility(View.VISIBLE);
    LinearLayout card = u.card(loveJarSlot, Color.WHITE);
    ((LinearLayout.LayoutParams) card.getLayoutParams()).topMargin = 0;
    card.setBackground(u.shape(Color.WHITE, 18, 0xffe6e2f5));
    card.setPadding(u.dp(14), u.dp(14), u.dp(14), u.dp(14));
    LinearLayout head = u.row(8);
    head.addView(u.label("PINNED IN OUR LOVE JAR"), new LinearLayout.LayoutParams(0, -2, 1));
    TextView openJar = u.text("Write ♡", 11, Ui.PURPLE);
    Compat.font(openJar, R.font.dm_sans, 600);
    head.addView(openJar);
    card.addView(head);
    if (pinned.isEmpty()) {
      u.add(card, u.text("Drop a warm note in our Love Jar and pin it right here on Home. ♡", 13, Ui.MUTED), 6);
    } else {
      int shown = Math.min(2, pinned.size());
      for (int i = 0; i < shown; i++) {
        JSONObject m = pinned.get(i);
        String fromRaw = m.optString("from");
        String who = "asnat".equals(fromRaw) || "asechka".equals(fromRaw) ? "Asnat" : "Youssef";
        String body = m.optString("text", m.optString("preview", ""));
        u.add(card, u.text("📌 “" + body + "” — " + who, 14, Ui.INK), 8);
      }
    }
    card.setOnClickListener(v -> {
      if (activity instanceof MainActivity) ((MainActivity) activity).openLoveJar();
    });
  }

  private void renderMomentSong(JSONObject music) {
    if (momentSlot == null) return;
    JSONObject moment = music == null ? null : music.optJSONObject("moment");
    String sig = moment == null ? "empty" : moment.toString();
    if (sig.equals(lastMomentSignature)) return;
    lastMomentSignature = sig;
    momentSlot.removeAllViews();
    boolean hasSong = moment != null && !moment.optString("title").isEmpty();
    if (!hasSong) {
      momentSlot.setVisibility(View.GONE);
      return;
    }
    momentSlot.setVisibility(View.VISIBLE);
    LinearLayout card = u.card(momentSlot, Color.WHITE);
    ((LinearLayout.LayoutParams) card.getLayoutParams()).topMargin = 0;
    card.setBackground(u.shape(Color.WHITE, 18, 0xffe6e2f5));
    card.setPadding(u.dp(12), u.dp(12), u.dp(12), u.dp(12));
    LinearLayout row = u.row(12);
    row.setGravity(Gravity.CENTER_VERTICAL);
    if (hasSong) {
      ImageView art = new ImageView(activity);
      art.setScaleType(ImageView.ScaleType.CENTER_CROP);
      art.setBackground(u.shape(Ui.PALE, 12));
      art.setClipToOutline(true);
      row.addView(art, new LinearLayout.LayoutParams(u.dp(50), u.dp(50)));
      if (activity instanceof MainActivity) ((MainActivity) activity).feedImages().load(moment.optString("artworkUrl"), art);
    } else {
      FrameLayout badge = new FrameLayout(activity);
      badge.setBackground(u.shape(Ui.PALE, 12));
      badge.addView(Glyph.view(activity, "music", Ui.PURPLE), new FrameLayout.LayoutParams(u.dp(20), u.dp(20), Gravity.CENTER));
      row.addView(badge, new LinearLayout.LayoutParams(u.dp(44), u.dp(44)));
    }
    LinearLayout copy = u.column();
    copy.addView(u.label("SONG OF THE MOMENT"));
    if (hasSong) {
      TextView title = u.text(moment.optString("title"), 14, Ui.INK);
      Compat.font(title, R.font.dm_sans, 600);
      title.setSingleLine(true);
      title.setEllipsize(android.text.TextUtils.TruncateAt.END);
      u.add(copy, title, 2);
      String subText = moment.optString("artist") + (!moment.optString("note").isEmpty() ? " · " + moment.optString("note") : "");
      TextView sub = u.text(subText, 11, Ui.MUTED);
      sub.setSingleLine(true);
      sub.setEllipsize(android.text.TextUtils.TruncateAt.END);
      u.add(copy, sub, 2);
    } else {
      u.add(copy, u.text("Pick the track on repeat right now", 13, Ui.MUTED), 2);
    }
    row.addView(copy, new LinearLayout.LayoutParams(0, -2, 1));
    TextView swap = u.text(hasSong ? "Swap" : "Pick", 12, Ui.PURPLE);
    Compat.font(swap, R.font.dm_sans, 600);
    swap.setPadding(u.dp(12), u.dp(7), u.dp(12), u.dp(7));
    swap.setBackground(u.shape(Ui.PALE, 100));
    row.addView(swap);
    card.addView(row);
    if (!hasSong) {
      card.setOnClickListener(v -> {
        if (activity instanceof MainActivity) ((MainActivity) activity).searchMomentMusic();
      });
      return;
    }
    swap.setOnClickListener(v -> {
      if (activity instanceof MainActivity) ((MainActivity) activity).searchMomentMusic();
    });
    card.setOnClickListener(v -> {
      String url = moment.optString("trackUrl");
      if (!url.isEmpty()) {
        try { activity.startActivity(new android.content.Intent(android.content.Intent.ACTION_VIEW, android.net.Uri.parse(url))); } catch (Exception ignored) {}
      } else if (activity instanceof MainActivity) ((MainActivity) activity).searchMomentMusic();
    });
  }

  private void renderThrowbacks(JSONObject daily) {
    if (throwbackSlot == null) return;
    JSONObject item = daily == null ? null : daily.optJSONObject("throwback");
    if (item == null && daily != null) {
      JSONArray arr = daily.optJSONArray("throwbacks");
      if (arr != null && arr.length() > 0) item = arr.optJSONObject(0);
    }
    String sig = item == null ? "none" : item.toString();
    if (sig.equals(lastThrowbackSignature)) return;
    lastThrowbackSignature = sig;
    throwbackSlot.removeAllViews();
    if (item == null) {
      throwbackSlot.setVisibility(View.GONE);
      return;
    }
    throwbackSlot.setVisibility(View.VISIBLE);
    LinearLayout card = u.card(throwbackSlot, Ui.BLUE);
    ((LinearLayout.LayoutParams) card.getLayoutParams()).topMargin = 0;
    card.setBackground(u.shape(Ui.BLUE, 18, 0x1a6b5cb5));
    String badge = item.optString("throwbackLabel", item.optString("label", "THROWBACK"));
    u.add(card, u.label("ON THIS DAY · " + badge.toUpperCase(Locale.US)), 0);
    String text = item.optString("text", item.optString("caption", item.optString("title", "")));
    if (!text.isEmpty()) u.add(card, u.title(text, 16), 6);
    if (!item.optString("date").isEmpty()) u.add(card, u.text(item.optString("date"), 12, Ui.MUTED), 4);
  }

  private String shortBeginning(long start) {
    java.text.SimpleDateFormat format =
        new java.text.SimpleDateFormat("MMM d, yyyy · h:mm a", Locale.US);
    format.setTimeZone(TimeZone.getTimeZone("America/New_York"));
    return format.format(new Date(start));
  }

  Ui.Sheet history() {
    JSONObject d = data(), days = d.optJSONObject("heartDays");
    ArrayList<String> keys = new ArrayList<>();
    if (days != null) {
      Iterator<String> it = days.keys();
      while (it.hasNext()) keys.add(it.next());
    }
    Collections.sort(keys, Collections.reverseOrder());
    Ui.Sheet sheet =
        u.sheet("Our little heart history", "Every heart counts. Days follow Eastern time.");
    long me = 0, her = 0;
    for (String day : keys) {
      me += HeartCounts.count(d, day, "me");
      her += HeartCounts.count(d, day, "asechka");
    }
    long total = me + her;
    long nextMark = nextHeartMilestone(total);
    sheet.note("All time · Youssef " + me + " ♡  ·  Asnat " + her + " ♡  (Total " + total + ")");
    sheet.note("Next milestone · " + total + " / " + nextMark + " hearts (" + Math.min(99, (total * 100) / Math.max(1, nextMark)) + "%)");
    SharedHeartStreak shared =
        SharedHeartStreak.calculate(d, SharedHeartStreak.today(d, api.connected()));
    sheet.note(
        "Our shared streak · "
            + shared.days
            + " days · "
            + shared.lives
            + (shared.lives == 1 ? " life" : " lives"));

    // 7-day weekly heart recap chart
    String today = SharedHeartStreak.today(d, api.connected());
    String[] weekDays = new String[7];
    long[] weekTotals = new long[7];
    long maxDay = 1;
    String cursor = today;
    for (int i = 6; i >= 0; i--) {
      weekDays[i] = cursor;
      weekTotals[i] = HeartCounts.count(d, cursor, "me") + HeartCounts.count(d, cursor, "asechka");
      if (weekTotals[i] > maxDay) maxDay = weekTotals[i];
      cursor = HeartCounts.previous(cursor);
    }
    LinearLayout chartCard = u.card(sheet.items, Color.WHITE);
    u.add(chartCard, u.label("7-DAY HEART RECAP"), 0);
    for (int i = 0; i < 7; i++) {
      LinearLayout barRow = u.row(8);
      barRow.setGravity(Gravity.CENTER_VERTICAL);
      TextView dayLbl = u.text(weekDays[i].length() >= 10 ? weekDays[i].substring(5) : weekDays[i], 11, Ui.MUTED);
      barRow.addView(dayLbl, new LinearLayout.LayoutParams(u.dp(42), -2));
      FrameLayout track = new FrameLayout(activity);
      track.setBackground(u.shape(Ui.PALE, 6));
      View fill = new View(activity);
      fill.setBackground(u.shape(Ui.PRIMARY, 6));
      int pct = (int) Math.max(weekTotals[i] > 0 ? 8 : 0, (weekTotals[i] * 100) / maxDay);
      LinearLayout fillWrap = new LinearLayout(activity);
      fillWrap.setOrientation(LinearLayout.HORIZONTAL);
      fillWrap.addView(fill, new LinearLayout.LayoutParams(0, u.dp(10), pct));
      fillWrap.addView(new View(activity), new LinearLayout.LayoutParams(0, u.dp(10), Math.max(0, 100 - pct)));
      track.addView(fillWrap, new FrameLayout.LayoutParams(-1, u.dp(10)));
      barRow.addView(track, new LinearLayout.LayoutParams(0, u.dp(10), 1));
      TextView numLbl = u.text(String.valueOf(weekTotals[i]), 11, Ui.PURPLE);
      barRow.addView(numLbl, new LinearLayout.LayoutParams(u.dp(36), -2));
      u.add(chartCard, barRow, 6);
    }

    sheet.note(
        "One heart from either of us keeps our day. A missed day uses a life; without one, we start"
            + " again. Unused lives stack.");
    sheet.note("Next life · " + shared.nextLifeOn + " · one more every month on the 12th");
    for (String day : shared.protectedDays) sheet.note(day + " · protected with a life ♡");
    if (keys.isEmpty()) sheet.note("Your first heart starts our story here.");
    for (String day : keys)
      sheet.note(
          day
              + "\nYoussef  "
              + HeartCounts.count(d, day, "me")
              + " ♡    Asnat  "
              + HeartCounts.count(d, day, "asechka")
              + " ♡");
    sheet.show();
    return sheet;
  }

  void close() {
    if (closed) return;
    closed = true;
    if (heartPulse != null) {
      heartPulse.cancel();
      heartPulse = null;
    }
    if (locationCard != null) locationCard.close();
    main.removeCallbacksAndMessages(null);
    drainTaps();
    heartWriter.execute(
        () ->
            main.post(
                () -> {
                  if (!activity.isDestroyed()) flush.run();
                }));
    heartWriter.shutdown();
  }

  static final class HeartRain extends HeartOverlay {
    HeartRain(Activity activity) {
      super(activity);
    }
  }
}
